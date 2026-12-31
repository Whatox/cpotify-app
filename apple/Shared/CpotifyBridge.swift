import Foundation
import AVFoundation
import MediaPlayer
import SwiftUI

#if os(iOS)
import UIKit
import SafariServices
#elseif os(macOS)
import AppKit
#endif

struct UserDTO: Codable {
    let name: String
    let avatar: String
}

struct TrackItem: Codable, Identifiable, Equatable {
    let uri: String
    let id: String
    let title: String
    let artist: String
    let album: String
    let art: String
    let duration_ms: UInt64

    var durationSecs: Double { Double(duration_ms) / 1000.0 }
}

struct PlaylistItem: Codable, Identifiable, Equatable {
    var id: String { uri }
    let uri: String
    let title: String
    let owner: String
    let art: String
}

struct HomeResponse: Codable {
    let ok: Bool
    let error: String?
    let user: UserDTO?
    let liked: [TrackItem]?
    let playlists: [PlaylistItem]?
    let recents: [TrackItem]?
}

struct SearchResponse: Codable {
    let ok: Bool
    let error: String?
    let tracks: [TrackItem]?
    let playlists: [PlaylistItem]?
}

struct PlaylistDetailResponse: Codable {
    let ok: Bool
    let error: String?
    let uri: String?
    let title: String?
    let owner: String?
    let art: String?
    let tracks: [TrackItem]?
}

struct OAuthStartResponse: Codable {
    let ok: Bool
    let url: String?
    let error: String?
}

struct OAuthPollResponse: Codable {
    let status: String
    let error: String?
}

struct AudioPrepareResponse: Codable {
    let ok: Bool
    let path: String?
    let error: String?
}

struct LyricsResponse: Codable {
    let ok: Bool
    let synced: String?
    let plain: String?
}

struct LyricLine: Identifiable, Equatable {
    let id = UUID()
    let time: Double
    let text: String
}

enum CpotifyFFI {
    private static func takeString(_ ptr: UnsafeMutablePointer<CChar>?) -> String {
        guard let ptr else { return "{}" }
        defer { cpotify_free_string(ptr) }
        return String(cString: ptr)
    }

    static func initEngine() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("Cpotify", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        dir.path.withCString { _ = cpotify_init($0) }
    }

    static func hasSession() -> Bool {
        cpotify_has_session() == 1
    }

    static func logout() {
        _ = cpotify_logout()
    }

    static func startOAuth() -> OAuthStartResponse? {
        let json = takeString(cpotify_start_oauth_json())
        return try? JSONDecoder().decode(OAuthStartResponse.self, from: Data(json.utf8))
    }

    static func pollOAuth() -> OAuthPollResponse? {
        let json = takeString(cpotify_poll_oauth_json())
        return try? JSONDecoder().decode(OAuthPollResponse.self, from: Data(json.utf8))
    }

    static func fetchHome() -> HomeResponse? {
        let json = takeString(cpotify_get_home_json())
        return try? JSONDecoder().decode(HomeResponse.self, from: Data(json.utf8))
    }

    static func search(_ query: String) -> SearchResponse? {
        let json = query.withCString { takeString(cpotify_search_json($0)) }
        return try? JSONDecoder().decode(SearchResponse.self, from: Data(json.utf8))
    }

    static func fetchPlaylist(_ uri: String) -> PlaylistDetailResponse? {
        let json = uri.withCString { takeString(cpotify_get_playlist_json($0)) }
        return try? JSONDecoder().decode(PlaylistDetailResponse.self, from: Data(json.utf8))
    }

    static func fetchLyrics(artist: String, title: String, durationMs: UInt64) -> LyricsResponse? {
        let json = artist.withCString { aPtr in
            title.withCString { tPtr in
                takeString(cpotify_get_lyrics_json(aPtr, tPtr, durationMs))
            }
        }
        return try? JSONDecoder().decode(LyricsResponse.self, from: Data(json.utf8))
    }

    static func prepareAudio(_ trackUri: String) -> AudioPrepareResponse? {
        let json = trackUri.withCString { takeString(cpotify_prepare_audio_json($0)) }
        return try? JSONDecoder().decode(AudioPrepareResponse.self, from: Data(json.utf8))
    }
}

#if os(iOS)
struct SafariAuthSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let vc = SFSafariViewController(url: url)
        vc.preferredBarTintColor = UIColor(red: 0.08, green: 0.07, blue: 0.06, alpha: 1.0)
        vc.preferredControlTintColor = UIColor(red: 1.0, green: 0.55, blue: 0.34, alpha: 1.0)
        vc.dismissButtonStyle = .cancel
        return vc
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
#endif

@MainActor
final class CpotifyStore: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var isAuthenticated = false
    @Published var authLoading = false
    @Published var authError: String?
    @Published var oauthSheetURL: URL?

    @Published var user: UserDTO?
    @Published var likedTracks: [TrackItem] = []
    @Published var recentTracks: [TrackItem] = []
    @Published var playlists: [PlaylistItem] = []
    @Published var homeLoading = false

    @Published var searchQuery = ""
    @Published var searchTracks: [TrackItem] = []
    @Published var searchPlaylists: [PlaylistItem] = []
    @Published var searchLoading = false

    @Published var queue: [TrackItem] = []
    @Published var queueIndex: Int = 0
    @Published var currentTrack: TrackItem?
    @Published var isPlaying = false
    @Published var isBuffering = false
    @Published var playbackError: String?
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0

    @Published var syncedLyrics: [LyricLine] = []
    @Published var plainLyrics: String = ""
    @Published var showNowPlaying = false

    private var player: AVAudioPlayer?
    private var progressTimer: Timer?
    private var playGeneration: Int = 0
    private var currentArtwork: MPMediaItemArtwork?
    #if os(iOS)
    private var bgTask: UIBackgroundTaskIdentifier = .invalid
    private var isInForeground: Bool = true
    #endif

    override init() {
        super.init()
        activateAudioSession()
        configureRemoteCommands()
        #if os(iOS)
        UIApplication.shared.beginReceivingRemoteControlEvents()
        NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isInForeground = false
                self.updateNowPlayingInfo()
            }
        }
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isInForeground = false
                self.updateNowPlayingInfo()
            }
        }
        NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isInForeground = true
                MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            }
        }
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self,
                  let info = note.userInfo,
                  let typeVal = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeVal) else { return }
            Task { @MainActor in
                if type == .began {
                    self.isPlaying = false
                    self.updateNowPlayingInfo()
                } else if type == .ended {
                    let optVal = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                    if AVAudioSession.InterruptionOptions(rawValue: optVal).contains(.shouldResume) {
                        self.resume()
                    }
                }
            }
        }
        #endif
        Task.detached {
            CpotifyFFI.initEngine()
            let has = CpotifyFFI.hasSession()
            await MainActor.run {
                self.isAuthenticated = has
                if has {
                    self.loadHome()
                }
            }
        }
    }

    private func activateAudioSession() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true, options: [])
        } catch {
            // Best-effort activation
        }
        #endif
    }

    private func configureRemoteCommands() {
        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.isEnabled = true
        cc.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        cc.pauseCommand.isEnabled = true
        cc.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        cc.togglePlayPauseCommand.isEnabled = true
        cc.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        cc.nextTrackCommand.isEnabled = true
        cc.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playNext() }
            return .success
        }
        cc.previousTrackCommand.isEnabled = true
        cc.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playPrev() }
            return .success
        }
        cc.changePlaybackPositionCommand.isEnabled = true
        cc.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let ev = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: ev.positionTime) }
            return .success
        }
    }

    func startLogin() {
        authError = nil
        authLoading = true
        Task.detached {
            guard let start = CpotifyFFI.startOAuth(), start.ok, let urlStr = start.url, let url = URL(string: urlStr) else {
                await MainActor.run {
                    self.authLoading = false
                    self.authError = "Не удалось запустить сервер входа"
                }
                return
            }
            await MainActor.run {
                #if os(iOS)
                // Open inside in-app SFSafariViewController so Cpotify stays foreground
                // and auto-dismisses the sheet the instant Spotify redirects back.
                self.oauthSheetURL = url
                #elseif os(macOS)
                NSWorkspace.shared.open(url)
                #endif
            }
            for _ in 0..<400 {
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard let poll = CpotifyFFI.pollOAuth() else { continue }
                if poll.status == "ok" {
                    await MainActor.run {
                        self.oauthSheetURL = nil
                        self.authLoading = false
                        self.isAuthenticated = true
                        self.loadHome()
                    }
                    return
                } else if poll.status == "error" {
                    await MainActor.run {
                        self.oauthSheetURL = nil
                        self.authLoading = false
                        self.authError = poll.error ?? "Ошибка входа"
                    }
                    return
                }
            }
            await MainActor.run {
                self.oauthSheetURL = nil
                self.authLoading = false
                self.authError = "Время ожидания входа истекло"
            }
        }
    }

    func logout() {
        stopPlayback()
        CpotifyFFI.logout()
        isAuthenticated = false
        user = nil
        likedTracks = []
        recentTracks = []
        playlists = []
    }

    func loadHome() {
        homeLoading = true
        Task.detached {
            let res = CpotifyFFI.fetchHome()
            await MainActor.run {
                self.homeLoading = false
                if let res, res.ok {
                    self.user = res.user
                    self.likedTracks = res.liked ?? []
                    self.playlists = res.playlists ?? []
                    self.recentTracks = res.recents ?? []
                }
            }
        }
    }

    func performSearch() {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            searchTracks = []
            searchPlaylists = []
            return
        }
        searchLoading = true
        Task.detached {
            let res = CpotifyFFI.search(q)
            await MainActor.run {
                self.searchLoading = false
                if let res, res.ok {
                    self.searchTracks = res.tracks ?? []
                    self.searchPlaylists = res.playlists ?? []
                }
            }
        }
    }

    func play(track: TrackItem, in list: [TrackItem]) {
        if let idx = list.firstIndex(of: track) {
            queue = list
            queueIndex = idx
        } else {
            queue = [track]
            queueIndex = 0
        }
        startCurrentTrack()
    }

    func playNext() {
        guard !queue.isEmpty else { return }
        queueIndex = (queueIndex + 1) % queue.count
        startCurrentTrack()
    }

    func playPrev() {
        guard !queue.isEmpty else { return }
        if currentTime > 3.0 {
            seek(to: 0)
            return
        }
        queueIndex = (queueIndex - 1 + queue.count) % queue.count
        startCurrentTrack()
    }

    func togglePlayPause() {
        if isPlaying { pause() } else { resume() }
    }

    func pause() {
        player?.pause()
        isPlaying = false
        updateNowPlayingInfo()
    }

    func resume() {
        activateAudioSession()
        guard let player else {
            if currentTrack != nil { startCurrentTrack() }
            return
        }
        player.play()
        isPlaying = true
        updateNowPlayingInfo()
    }

    func seek(to seconds: Double) {
        guard let player else { return }
        let clamped = max(0, min(seconds, player.duration))
        player.currentTime = clamped
        currentTime = clamped
        updateNowPlayingInfo()
    }

    func stopPlayback() {
        player?.stop()
        player = nil
        progressTimer?.invalidate()
        progressTimer = nil
        isPlaying = false
        isBuffering = false
        currentTrack = nil
        currentArtwork = nil
        currentTime = 0
        duration = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func startCurrentTrack() {
        guard queue.indices.contains(queueIndex) else { return }
        let track = queue[queueIndex]
        playGeneration += 1
        let gen = playGeneration

        activateAudioSession()
        player?.stop()
        player = nil
        currentTrack = track
        currentArtwork = nil
        currentTime = 0
        duration = track.durationSecs
        isPlaying = false
        isBuffering = true
        playbackError = nil
        syncedLyrics = []
        plainLyrics = ""

        updateNowPlayingInfo()
        loadArtwork(for: track, generation: gen)
        loadLyrics(for: track)

        #if os(iOS)
        if self.bgTask != .invalid {
            UIApplication.shared.endBackgroundTask(self.bgTask)
            self.bgTask = .invalid
        }
        self.bgTask = UIApplication.shared.beginBackgroundTask(withName: "CpotifyTrackLoad") { [weak self] in
            Task { @MainActor in
                guard let self, self.bgTask != .invalid else { return }
                UIApplication.shared.endBackgroundTask(self.bgTask)
                self.bgTask = .invalid
            }
        }
        #endif

        Task.detached {
            let res = CpotifyFFI.prepareAudio(track.uri)
            await MainActor.run {
                #if os(iOS)
                defer {
                    if self.bgTask != .invalid {
                        UIApplication.shared.endBackgroundTask(self.bgTask)
                        self.bgTask = .invalid
                    }
                }
                #endif
                guard self.playGeneration == gen else { return }
                self.isBuffering = false
                guard let res, res.ok, let path = res.path else {
                    self.playbackError = res?.error ?? "Не удалось загрузить трек"
                    return
                }
                do {
                    self.activateAudioSession()
                    let url = URL(fileURLWithPath: path)
                    let avp = try AVAudioPlayer(contentsOf: url)
                    avp.delegate = self
                    avp.prepareToPlay()
                    avp.play()
                    self.player = avp
                    self.duration = avp.duration > 0 ? avp.duration : track.durationSecs
                    self.isPlaying = true
                    self.startProgressTimer()
                    self.updateNowPlayingInfo()
                } catch {
                    self.playbackError = "Ошибка аудиоплеера: \(error.localizedDescription)"
                }
            }
        }
    }

    private func loadArtwork(for track: TrackItem, generation: Int) {
        guard let url = URL(string: track.art), !track.art.isEmpty else { return }
        Task.detached {
            guard let (data, _) = try? await URLSession.shared.data(from: url) else { return }
            #if os(iOS)
            guard let img = UIImage(data: data) else { return }
            let art = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
            #elseif os(macOS)
            guard let img = NSImage(data: data) else { return }
            let art = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
            #endif
            await MainActor.run {
                guard self.playGeneration == generation else { return }
                self.currentArtwork = art
                self.updateNowPlayingInfo()
            }
        }
    }

    private func loadLyrics(for track: TrackItem) {
        let trackUri = track.uri
        Task.detached {
            let res = CpotifyFFI.fetchLyrics(artist: track.artist, title: track.title, durationMs: track.duration_ms)
            let parsed = Self.parseLRC(res?.synced ?? "")
            let plain = res?.plain ?? ""
            await MainActor.run {
                guard self.currentTrack?.uri == trackUri else { return }
                self.syncedLyrics = parsed
                self.plainLyrics = plain
            }
        }
    }

    private nonisolated static func parseLRC(_ raw: String) -> [LyricLine] {
        var out: [LyricLine] = []
        for line in raw.components(separatedBy: .newlines) {
            guard line.hasPrefix("["), let close = line.firstIndex(of: "]") else { continue }
            let stamp = String(line[line.index(after: line.startIndex)..<close])
            let text = String(line[line.index(after: close)...]).trimmingCharacters(in: .whitespaces)
            let parts = stamp.split(separator: ":")
            guard parts.count == 2, let mins = Double(parts[0]), let secs = Double(parts[1]) else { continue }
            if !text.isEmpty {
                out.append(LyricLine(time: mins * 60.0 + secs, text: text))
            }
        }
        return out.sorted { $0.time < $1.time }
    }

    private func startProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let p = self.player else { return }
                self.currentTime = p.currentTime
                if p.duration > 0 { self.duration = p.duration }
            }
        }
    }

    private func updateNowPlayingInfo() {
        #if os(iOS)
        if isInForeground {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        #endif
        guard let track = currentTrack else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue
        ]
        if let art = currentArtwork {
            info[MPMediaItemPropertyArtwork] = art
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            if flag {
                self.playNext()
            }
        }
    }
}
