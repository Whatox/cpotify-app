import Foundation
import AVFoundation
import MediaPlayer
import SwiftUI
import CryptoKit
import Security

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

struct WaveResponse: Codable {
    let ok: Bool
    let error: String?
    let tracks: [TrackItem]?
}

struct OkResponse: Codable {
    let ok: Bool
    let error: String?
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

enum RepeatMode: Int {
    case off = 0
    case all = 1
    case one = 2

    var next: RepeatMode {
        RepeatMode(rawValue: (rawValue + 1) % 3) ?? .off
    }
}

struct JamMemberDTO: Codable, Identifiable, Equatable {
    var id: UInt64 { sc_user_id }
    let sc_user_id: UInt64
    let username: String
    let avatar_url: String?
    let is_host: Bool
}

struct JamTrackDTO: Codable, Equatable {
    let id: UInt64
    let urn: String?
    let title: String
    let artist: String
    let artwork_url: String?
    let permalink_url: String?
    let duration_ms: UInt64

    func toTrackItem() -> TrackItem {
        let spUri: String
        if let urn, urn.hasPrefix("spotify:track:") {
            spUri = urn
        } else if let link = permalink_url, let part = link.components(separatedBy: "/track/").last?.components(separatedBy: "?").first, !part.isEmpty {
            spUri = "spotify:track:\(part)"
        } else {
            spUri = urn ?? ""
        }
        let spId = spUri.components(separatedBy: ":").last ?? "\(id)"
        return TrackItem(
            uri: spUri,
            id: spId,
            title: title,
            artist: artist,
            album: "",
            art: artwork_url ?? "",
            duration_ms: duration_ms
        )
    }
}

struct JamRoomDTO: Codable, Equatable {
    let code: String
    let revision: UInt64
    let host_user_id: UInt64
    let guests_can_add_to_queue: Bool
    let current_track: JamTrackDTO?
    let is_playing: Bool
    let position_ms: UInt64
    let queue: [JamTrackDTO]
    let members: [JamMemberDTO]
}

struct ConnectDeviceDTO: Codable, Identifiable, Equatable {
    var id: String { device_id }
    let device_id: String
    let name: String
    let device_type: String
    let is_playing: Bool
    let track: JamTrackDTO?
    let position_ms: UInt64
}

struct PlayHistoryRecord: Codable, Identifiable {
    var id: String { uri }
    let uri: String
    let title: String
    let artist: String
    let art: String
    var playCount: Int
    var listenedSecs: Double
}

enum CpotifyFFI {
    private static func takeString(_ ptr: UnsafeMutablePointer<CChar>?) -> String {
        guard let ptr else { return "{}" }
        defer { cpotify_free_string(ptr) }
        return String(cString: ptr)
    }

    static func initEngine() {
        let fm = FileManager.default
        var candidates: [URL] = []
        if let appSup = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            candidates.append(appSup.appendingPathComponent("Cpotify", isDirectory: true))
        }
        if let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first {
            candidates.append(caches.appendingPathComponent("Cpotify", isDirectory: true))
        }
        #if os(iOS)
        candidates.append(URL(fileURLWithPath: "/var/jb/var/mobile/Library/Caches/Cpotify", isDirectory: true))
        candidates.append(URL(fileURLWithPath: "/tmp/Cpotify", isDirectory: true))
        #endif
        candidates.append(fm.temporaryDirectory.appendingPathComponent("Cpotify", isDirectory: true))

        var chosen = fm.temporaryDirectory.appendingPathComponent("Cpotify", isDirectory: true)
        for dir in candidates {
            do {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let probe = dir.appendingPathComponent(".write_test")
                try Data("ok".utf8).write(to: probe)
                try? fm.removeItem(at: probe)
                chosen = dir
                break
            } catch {
                continue
            }
        }
        chosen.path.withCString { _ = cpotify_init($0) }
    }

    static func hasSession() -> Bool { cpotify_has_session() == 1 }
    static func logout() { _ = cpotify_logout() }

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

    static func fetchWave(_ seedUri: String) -> WaveResponse? {
        let json = seedUri.withCString { takeString(cpotify_get_wave_json($0)) }
        return try? JSONDecoder().decode(WaveResponse.self, from: Data(json.utf8))
    }

    static func setLike(_ trackUri: String, liked: Bool) -> OkResponse? {
        let json = trackUri.withCString { takeString(cpotify_set_like_json($0, liked ? 1 : 0)) }
        return try? JSONDecoder().decode(OkResponse.self, from: Data(json.utf8))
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
    @Published var likedUris: Set<String> = []
    @Published var recentTracks: [TrackItem] = []
    @Published var playlists: [PlaylistItem] = []
    @Published var homeLoading = false
    @Published var waveLoading = false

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
    @Published var shuffleEnabled = false
    @Published var repeatMode: RepeatMode = .off

    @Published var syncedLyrics: [LyricLine] = []
    @Published var plainLyrics: String = ""
    @Published var showNowPlaying = false
    @Published var showRecap = false
    @Published var showDevices = false
    @Published var showSettings = false

    // iOS Self-Hosted Update state
    let appVersion = "1.0.4"
    @Published var iosUpdateAvailable = false
    @Published var iosLatestVersion = ""
    @Published var iosUpdateURL = ""
    @Published var iosUpdateNotes: [String] = []
    @Published var iosUpdateChecking = false

    // Canvas & LockScreen / Dynamic Island tweak state
    @Published var currentCanvasURL: String? = nil
    @Published var enableCanvasWallpaper: Bool = UserDefaults.standard.object(forKey: "cp_canvas_wall") as? Bool ?? true
    @Published var enableVideoCanvas: Bool = UserDefaults.standard.object(forKey: "cp_canvas_video") as? Bool ?? true
    @Published var enableLockScreenLyrics: Bool = UserDefaults.standard.object(forKey: "cp_ls_lyrics") as? Bool ?? true
    @Published var enableIslandLyrics: Bool = UserDefaults.standard.object(forKey: "cp_di_lyrics") as? Bool ?? true
    @Published var wallpaperDim: Double = UserDefaults.standard.object(forKey: "cp_wall_dim") as? Double ?? 0.35

    private var lastPublishedLyricLine: String = ""
    private var lastPublishedTrackId: String = ""
    private var lastPublishedPlaying: Bool = false

    // Discord Social SDK OAuth2 PKCE + Headless Sessions RPC
    nonisolated static let discordAppId = "1236284729846665266"
    nonisolated static let discordRedirectUri = "discord-1236284729846665266:/authorize/callback"
    @Published var discordConnected: Bool = !(UserDefaults.standard.string(forKey: "cp_discord_access") ?? "").isEmpty
    @Published var discordUsername: String = UserDefaults.standard.string(forKey: "cp_discord_user") ?? ""
    @Published var discordRpcEnabled: Bool = UserDefaults.standard.object(forKey: "cp_discord_rpc_on") as? Bool ?? true
    /// 0 = Cpotify, 1 = Исполнитель (state), 2 = Название трека (details)
    @Published var discordStatusDisplay: Int = UserDefaults.standard.integer(forKey: "cp_discord_status_display")
    @Published var discordAuthLoading: Bool = false
    @Published var discordError: String? = nil

    // Privacy & Social
    @Published var ghostMode: Bool = UserDefaults.standard.bool(forKey: "cp_ghost_mode")
    @Published var privateProfile: Bool = UserDefaults.standard.bool(forKey: "cp_private_profile")
    @Published var shareTrackToFriendTarget: TrackItem? = nil

    private var discordCodeVerifier: String = ""
    private var discordOAuthState: String = ""
    private var discordHeadlessToken: String? = UserDefaults.standard.string(forKey: "cp_discord_headless")
    private var discordExternalAssetCache: [String: String] = [:]
    private var discordLastPushAt: Date = .distantPast
    private var discordLastTrackId: String = ""
    private var discordLastPlaying: Bool = false

    // Jam & Connect state
    @Published var jamConnected = false
    @Published var jamRoom: JamRoomDTO?
    @Published var jamError: String?
    @Published var jamJoinCode = ""
    @Published var jamToast: String?
    @Published var connectDevices: [ConnectDeviceDTO] = []

    let localDeviceId: String = {
        if let saved = UserDefaults.standard.string(forKey: "cpotify_device_id"), !saved.isEmpty {
            return saved
        }
        let fresh = UUID().uuidString
        UserDefaults.standard.set(fresh, forKey: "cpotify_device_id")
        return fresh
    }()

    var localDeviceName: String {
        #if os(iOS)
        return UIDevice.current.name
        #elseif os(macOS)
        return Host.current().localizedName ?? "MacBook"
        #else
        return "Cpotify"
        #endif
    }

    var localDeviceType: String {
        #if os(iOS)
        return "mobile"
        #else
        return "desktop"
        #endif
    }

    // Local listening stats for Year Recap
    @Published var playHistory: [PlayHistoryRecord] = []

    private var player: AVAudioPlayer?
    private var progressTimer: Timer?
    private var playGeneration: Int = 0
    private var currentArtwork: MPMediaItemArtwork?
    private var wsTask: URLSessionWebSocketTask?
    private var wsPingTimer: Timer?
    private var localUserId: UInt64 = 1
    private var applyingJamSync = false

    #if os(iOS)
    private var bgTask: UIBackgroundTaskIdentifier = .invalid
    private var isInForeground: Bool = true
    #endif

    override init() {
        super.init()
        loadPlayHistory()
        activateAudioSession()
        configureRemoteCommands()
        saveTweakPreferences()
        checkIOSUpdates()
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
        self.broadcastConnectState()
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
        self.broadcastConnectState()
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
        self.broadcastConnectState()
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

    var jamIsHost: Bool {
        guard let room = jamRoom else { return false }
        return room.host_user_id == localUserId
    }

    var totalListenedMinutes: Int {
        let histMins = Int(playHistory.reduce(0.0) { $0 + $1.listenedSecs } / 60.0)
        if histMins > 0 { return histMins }
        return max(1, likedTracks.count * 3)
    }

    var topRecapTracks: [TrackItem] {
        if !playHistory.isEmpty {
            return playHistory
                .sorted { $0.playCount > $1.playCount }
                .prefix(5)
                .map { TrackItem(uri: $0.uri, id: $0.uri, title: $0.title, artist: $0.artist, album: "", art: $0.art, duration_ms: 180000) }
        }
        let base = !recentTracks.isEmpty ? recentTracks : likedTracks
        return Array(base.prefix(5))
    }

    var topRecapArtists: [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        if !playHistory.isEmpty {
            for h in playHistory {
                counts[h.artist, default: 0] += h.playCount
            }
        } else {
            for t in (recentTracks + likedTracks) {
                counts[t.artist, default: 0] += 1
            }
        }
        return counts
            .map { ($0.key, $0.value) }
            .sorted { $0.1 > $1.1 }
            .prefix(5)
            .map { $0 }
    }

    private func loadPlayHistory() {
        if let data = UserDefaults.standard.data(forKey: "cpotify_play_history"),
           let list = try? JSONDecoder().decode([PlayHistoryRecord].self, from: data) {
            self.playHistory = list
        }
    }

    private func recordPlay(_ track: TrackItem) {
        if let idx = playHistory.firstIndex(where: { $0.uri == track.uri }) {
            playHistory[idx].playCount += 1
            playHistory[idx].listenedSecs += max(30, track.durationSecs)
        } else {
            playHistory.append(PlayHistoryRecord(
                uri: track.uri,
                title: track.title,
                artist: track.artist,
                art: track.art,
                playCount: 1,
                listenedSecs: max(30, track.durationSecs)
            ))
        }
        if let data = try? JSONEncoder().encode(playHistory) {
            UserDefaults.standard.set(data, forKey: "cpotify_play_history")
        }
    }

    private func activateAudioSession() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true, options: [])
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
        disconnectJam()
        stopPlayback()
        CpotifyFFI.logout()
        isAuthenticated = false
        user = nil
        likedTracks = []
        likedUris = []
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
                    self.likedUris = Set(self.likedTracks.map(\.uri))
                    self.playlists = res.playlists ?? []
                    self.recentTracks = res.recents ?? []
                    if let name = res.user?.name, !name.isEmpty {
                        self.localUserId = Self.stableId(from: name)
                    }
                    self.connectJamIfNeeded()
                }
            }
        }
    }

    func startMyWave() {
        guard !waveLoading else { return }
        let seed = currentTrack?.uri ?? likedTracks.first?.uri ?? recentTracks.first?.uri ?? ""
        guard !seed.isEmpty else { return }
        waveLoading = true
        Task.detached {
            let res = CpotifyFFI.fetchWave(seed)
            await MainActor.run {
                self.waveLoading = false
                if let tracks = res?.tracks, !tracks.isEmpty {
                    self.play(track: tracks[0], in: tracks)
                }
            }
        }
    }

    func toggleLike(_ track: TrackItem) {
        let wasLiked = likedUris.contains(track.uri)
        if wasLiked {
            likedUris.remove(track.uri)
            likedTracks.removeAll { $0.uri == track.uri }
        } else {
            likedUris.insert(track.uri)
            likedTracks.insert(track, at: 0)
        }
        let uri = track.uri
        Task.detached {
            _ = CpotifyFFI.setLike(uri, liked: !wasLiked)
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
        if jamRoom != nil && jamIsHost && !applyingJamSync {
            sendJamPlayTrack(track, posMs: 0, isPlaying: true)
        }
    }

    func playNext() {
        guard !queue.isEmpty else { return }
        if repeatMode == .one {
            seek(to: 0)
            resume()
            return
        }
        if shuffleEnabled && queue.count > 1 {
            var nextIdx = Int.random(in: 0..<queue.count)
            if nextIdx == queueIndex { nextIdx = (queueIndex + 1) % queue.count }
            queueIndex = nextIdx
        } else {
            queueIndex = (queueIndex + 1) % queue.count
        }
        startCurrentTrack()
        if let tr = currentTrack, jamRoom != nil && jamIsHost && !applyingJamSync {
            sendJamPlayTrack(tr, posMs: 0, isPlaying: true)
        }
    }

    func playPrev() {
        guard !queue.isEmpty else { return }
        if currentTime > 3.0 {
            seek(to: 0)
            return
        }
        queueIndex = (queueIndex - 1 + queue.count) % queue.count
        startCurrentTrack()
        if let tr = currentTrack, jamRoom != nil && jamIsHost && !applyingJamSync {
            sendJamPlayTrack(tr, posMs: 0, isPlaying: true)
        }
    }

    func togglePlayPause() {
        if isPlaying { pause() } else { resume() }
    }

    func pause() {
        player?.pause()
        isPlaying = false
        updateNowPlayingInfo()
        publishTweakNowPlaying(force: true)
        updateDiscordRPC(force: true)
        if jamRoom != nil && jamIsHost && !applyingJamSync {
            sendJamSetPlaying(false, posMs: UInt64(currentTime * 1000))
        }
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
        publishTweakNowPlaying(force: true)
        updateDiscordRPC(force: true)
        if jamRoom != nil && jamIsHost && !applyingJamSync {
            sendJamSetPlaying(true, posMs: UInt64(currentTime * 1000))
        }
    }

    func seek(to seconds: Double) {
        guard let player else { return }
        let clamped = max(0, min(seconds, player.duration))
        player.currentTime = clamped
        currentTime = clamped
        updateNowPlayingInfo()
        updateDiscordRPC(force: true)
        if jamRoom != nil && jamIsHost && !applyingJamSync {
            sendJamSeek(posMs: UInt64(clamped * 1000))
        }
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
        currentCanvasURL = nil
        currentTime = 0
        duration = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        publishTweakNowPlaying(force: true)
        clearDiscordRPC()
    }

    private func startCurrentTrack(initialSeek: Double = 0, autoPlay: Bool = true) {
        guard queue.indices.contains(queueIndex) else { return }
        let track = queue[queueIndex]
        playGeneration += 1
        let gen = playGeneration

        activateAudioSession()
        player?.stop()
        player = nil
        currentTrack = track
        currentArtwork = nil
        currentTime = initialSeek
        duration = track.durationSecs
        isPlaying = false
        isBuffering = true
        playbackError = nil
        syncedLyrics = []
        plainLyrics = ""

        recordPlay(track)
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
                    if initialSeek > 0.5 && initialSeek < avp.duration {
                        avp.currentTime = initialSeek
                    }
                    if autoPlay {
                        avp.play()
                    }
                    self.player = avp
                    self.duration = avp.duration > 0 ? avp.duration : track.durationSecs
                    self.isPlaying = autoPlay
                    self.startProgressTimer()
                    self.updateNowPlayingInfo()
                    self.broadcastConnectState()
                    self.publishTweakNowPlaying(force: true)
                    self.updateDiscordRPC(force: true)
                } catch {
                    self.playbackError = "Ошибка аудиоплеера: \(error.localizedDescription)"
                }
            }
        }
    }

    // MARK: - Cpotify Jam WebSocket (compatible with Windows Cpotify)

    func connectJamIfNeeded() {
        guard wsTask == nil, let url = URL(string: "wss://cpotify.legitplayer.club/ws") else { return }
        let task = URLSession.shared.webSocketTask(with: url)
        self.wsTask = task
        task.resume()
        sendWS([
            "type": "hello",
            "sc_user_id": localUserId,
            "username": user?.name ?? "iPhone",
            "avatar_url": user?.avatar ?? "",
            "device_id": localDeviceId,
            "device_name": localDeviceName,
            "device_type": localDeviceType,
            "app_version": localDeviceType == "mobile" ? "1.0.0-ios" : "1.0.0-mac"
        ])
        wsPingTimer?.invalidate()
        wsPingTimer = Timer.scheduledTimer(withTimeInterval: 12.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.sendWS(["type": "ping", "client_ts_ms": UInt64(Date().timeIntervalSince1970 * 1000)])
            }
        }
        listenWS()
    }

    func disconnectJam() {
        wsPingTimer?.invalidate()
        wsPingTimer = nil
        wsTask?.cancel(with: .goingAway, reason: nil)
        wsTask = nil
        jamConnected = false
        jamRoom = nil
    }

    func createJamRoom() {
        jamError = nil
        connectJamIfNeeded()
        var payload: [String: Any] = [
            "type": "jam_create",
            "is_playing": isPlaying,
            "position_ms": UInt64(currentTime * 1000),
            "guests_can_add_to_queue": true,
            "queue": []
        ]
        if let tr = currentTrack {
            payload["track"] = jamTrackDict(tr)
        }
        sendWS(payload)
    }

    func joinJamRoom(code: String) {
        let clean = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !clean.isEmpty else { return }
        jamError = nil
        connectJamIfNeeded()
        sendWS(["type": "jam_join", "code": clean])
    }

    func leaveJamRoom() {
        sendWS(["type": "jam_leave"])
        jamRoom = nil
    }

    func endJamRoom() {
        sendWS(["type": "jam_end"])
        jamRoom = nil
    }

    func broadcastConnectState() {
        var payload: [String: Any] = [
            "type": "connect_state",
            "is_playing": isPlaying,
            "position_ms": UInt64(currentTime * 1000)
        ]
        if let tr = currentTrack {
            payload["track"] = jamTrackDict(tr)
        }
        sendWS(payload)
    }

    func transferPlayback(to device: ConnectDeviceDTO) {
        if device.device_id == localDeviceId {
            // Pull playback from whichever other device is currently playing
            if let active = connectDevices.first(where: { $0.device_id != localDeviceId && $0.track != nil }),
               let jtr = active.track {
                let item = jtr.toTrackItem()
                if !item.uri.isEmpty {
                    queue = [item]
                    queueIndex = 0
                    startCurrentTrack(initialSeek: Double(active.position_ms) / 1000.0, autoPlay: true)
                    sendRemote("pause", to: active)
                }
            }
            return
        }
        guard let tr = currentTrack else { return }
        sendWS([
            "type": "connect_transfer",
            "target_device_id": device.device_id,
            "track": jamTrackDict(tr),
            "position_ms": UInt64(currentTime * 1000),
            "is_playing": true
        ])
        pause()
    }

    func sendRemote(_ action: String, to device: ConnectDeviceDTO, posMs: UInt64 = 0) {
        sendWS([
            "type": "connect_remote",
            "target_device_id": device.device_id,
            "action": action,
            "position_ms": posMs
        ])
    }

    private func sendJamPlayTrack(_ tr: TrackItem, posMs: UInt64, isPlaying: Bool) {
        sendWS([
            "type": "jam_play_track",
            "track": jamTrackDict(tr),
            "position_ms": posMs,
            "is_playing": isPlaying
        ])
    }

    private func sendJamSetPlaying(_ playing: Bool, posMs: UInt64) {
        sendWS([
            "type": "jam_set_playing",
            "is_playing": playing,
            "position_ms": posMs
        ])
    }

    private func sendJamSeek(posMs: UInt64) {
        sendWS(["type": "jam_seek", "position_ms": posMs])
    }

    private func jamTrackDict(_ tr: TrackItem) -> [String: Any] {
        [
            "id": Self.stableId(from: tr.uri),
            "urn": tr.uri,
            "title": tr.title,
            "artist": tr.artist,
            "artwork_url": tr.art,
            "permalink_url": "https://open.spotify.com/track/\(tr.id)",
            "duration_ms": tr.duration_ms
        ]
    }

    private func sendWS(_ dict: [String: Any]) {
        guard let wsTask,
              let data = try? JSONSerialization.data(withJSONObject: dict),
              let text = String(data: data, encoding: .utf8) else { return }
        wsTask.send(.string(text)) { _ in }
    }

    private func listenWS() {
        wsTask?.receive { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                switch result {
                case .success(let message):
                    if case .string(let text) = message {
                        self.handleWSMessage(text)
                    }
                    self.listenWS()
                case .failure:
                    self.jamConnected = false
                    self.wsTask = nil
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    if self.isAuthenticated {
                        self.connectJamIfNeeded()
                    }
                }
            }
        }
    }

    private func handleWSMessage(_ text: String) {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String else { return }
        switch type {
        case "welcome":
            jamConnected = true
        case "error":
            jamError = obj["message"] as? String ?? "Ошибка Jam"
        case "room_closed":
            jamRoom = nil
            jamToast = obj["reason"] as? String ?? "Комната закрыта"
        case "jam_left":
            jamRoom = nil
        case "jam_state":
            if let roomObj = obj["room"],
               let roomData = try? JSONSerialization.data(withJSONObject: roomObj),
               let room = try? JSONDecoder().decode(JamRoomDTO.self, from: roomData) {
                self.jamRoom = room
                if !self.jamIsHost {
                    applyGuestJamRoom(room)
                }
            }
        case "connect_devices":
            if let arrObj = obj["devices"],
               let arrData = try? JSONSerialization.data(withJSONObject: arrObj),
               let list = try? JSONDecoder().decode([ConnectDeviceDTO].self, from: arrData) {
                self.connectDevices = list
            }
        case "connect_play":
            if let trObj = obj["track"],
               let trData = try? JSONSerialization.data(withJSONObject: trObj),
               let jtr = try? JSONDecoder().decode(JamTrackDTO.self, from: trData) {
                let item = jtr.toTrackItem()
                let pos = Double((obj["position_ms"] as? UInt64) ?? UInt64((obj["position_ms"] as? Int) ?? 0)) / 1000.0
                let shouldPlay = (obj["is_playing"] as? Bool) ?? true
                if !item.uri.isEmpty {
                    queue = [item]
                    queueIndex = 0
                    startCurrentTrack(initialSeek: pos, autoPlay: shouldPlay)
                }
            }
        case "connect_pause":
            player?.pause()
            isPlaying = false
            updateNowPlayingInfo()
            broadcastConnectState()
        case "connect_remote":
            let act = (obj["action"] as? String) ?? "toggle"
            switch act {
            case "toggle": togglePlayPause()
            case "pause": pause()
            case "play": resume()
            case "next": playNext()
            case "prev": playPrev()
            case "seek":
                let pos = Double((obj["position_ms"] as? UInt64) ?? UInt64((obj["position_ms"] as? Int) ?? 0)) / 1000.0
                seek(to: pos)
            default: break
            }
        default:
            break
        }
    }

    private func applyGuestJamRoom(_ room: JamRoomDTO) {
        guard let jtr = room.current_track else { return }
        let item = jtr.toTrackItem()
        guard !item.uri.isEmpty else { return }
        applyingJamSync = true
        defer { applyingJamSync = false }

        let targetSec = Double(room.position_ms) / 1000.0
        if currentTrack?.uri != item.uri {
            queue = [item] + room.queue.map { $0.toTrackItem() }
            queueIndex = 0
            startCurrentTrack(initialSeek: targetSec, autoPlay: room.is_playing)
        } else {
            if abs(currentTime - targetSec) > 1.2 {
                player?.currentTime = targetSec
                currentTime = targetSec
            }
            if room.is_playing && !isPlaying {
                activateAudioSession()
                player?.play()
                isPlaying = true
                updateNowPlayingInfo()
            } else if !room.is_playing && isPlaying {
                player?.pause()
                isPlaying = false
                updateNowPlayingInfo()
            }
        }
    }

    private static func stableId(from str: String) -> UInt64 {
        var h: UInt64 = 1469598103934665603
        for b in str.utf8 {
            h ^= UInt64(b)
            h = h &* 1099511628211
        }
        return (h & ((1 << 50) - 1)) | 1
    }

    // MARK: - Artwork & Lyrics

    private func loadArtwork(for track: TrackItem, generation: Int) {
        let raw = track.art.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        let proxied: String
        if raw.hasPrefix("https://i.scdn.co/") {
            proxied = "https://cpotify.legitplayer.club/img/" + raw.dropFirst("https://i.scdn.co/".count)
        } else if raw.hasPrefix("https://mosaic.scdn.co/") {
            proxied = "https://cpotify.legitplayer.club/mosaic/" + raw.dropFirst("https://mosaic.scdn.co/".count)
        } else {
            proxied = raw
        }
        guard let url = URL(string: proxied) else { return }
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
        self.broadcastConnectState()
            }
        }
    }

    private func loadLyrics(for track: TrackItem) {
        let trackUri = track.uri
        currentCanvasURL = nil
        loadCanvas(for: track)
        Task.detached {
            let res = CpotifyFFI.fetchLyrics(artist: track.artist, title: track.title, durationMs: track.duration_ms)
            let parsed = Self.parseLRC(res?.synced ?? "")
            let plain = res?.plain ?? ""
            await MainActor.run {
                guard self.currentTrack?.uri == trackUri else { return }
                self.syncedLyrics = parsed
                self.plainLyrics = plain
                self.publishTweakNowPlaying(force: true)
            }
        }
    }

    // MARK: - Self-Hosted iOS Updates, Canvas & LockScreen Tweak IPC

    func checkIOSUpdates() {
        #if os(iOS)
        iosUpdateChecking = true
        let ver = appVersion
        guard let url = URL(string: "https://cpotify.legitplayer.club/api/v1/updates/ios?current=\(ver)") else {
            iosUpdateChecking = false
            return
        }
        Task.detached {
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                await MainActor.run { self.iosUpdateChecking = false }
                return
            }
            let avail = obj["update_available"] as? Bool ?? false
            let latest = obj["latest"] as? [String: Any] ?? [:]
            let latestVer = latest["version"] as? String ?? ""
            let dlUrl = latest["download_url"] as? String ?? ""
            let notes = latest["notes_ru"] as? [String] ?? []
            await MainActor.run {
                self.iosUpdateChecking = false
                self.iosUpdateAvailable = avail
                self.iosLatestVersion = latestVer
                self.iosUpdateURL = dlUrl
                self.iosUpdateNotes = notes
            }
        }
        #endif
    }

    func loadCanvas(for track: TrackItem) {
        let trackUri = track.uri
        var comps = URLComponents(string: "https://cpotify.legitplayer.club/api/v1/canvas")
        comps?.queryItems = [
            URLQueryItem(name: "track_id", value: track.id),
            URLQueryItem(name: "title", value: track.title),
            URLQueryItem(name: "artist", value: track.artist),
        ]
        guard let url = comps?.url else { return }
        Task.detached {
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            let canvasUrl = obj["canvas_url"] as? String
            await MainActor.run {
                guard self.currentTrack?.uri == trackUri else { return }
                self.currentCanvasURL = (canvasUrl?.isEmpty == false) ? canvasUrl : nil
                self.publishTweakNowPlaying(force: true)
            }
        }
    }

    func saveTweakPreferences() {
        UserDefaults.standard.set(enableCanvasWallpaper, forKey: "cp_canvas_wall")
        UserDefaults.standard.set(enableVideoCanvas, forKey: "cp_canvas_video")
        UserDefaults.standard.set(enableLockScreenLyrics, forKey: "cp_ls_lyrics")
        UserDefaults.standard.set(enableIslandLyrics, forKey: "cp_di_lyrics")
        UserDefaults.standard.set(wallpaperDim, forKey: "cp_wall_dim")
        #if os(iOS)
        let dict: [String: Any] = [
            "enableCanvasWallpaper": enableCanvasWallpaper,
            "enableVideoCanvas": enableVideoCanvas,
            "enableLockScreenLyrics": enableLockScreenLyrics,
            "enableIslandLyrics": enableIslandLyrics,
            "wallpaperDim": wallpaperDim
        ]
        let paths = [
            "/var/jb/var/mobile/Library/Preferences/club.legitplayer.cpotifytweak.plist",
            "/var/mobile/Library/Preferences/club.legitplayer.cpotifytweak.plist"
        ]
        if let plistData = try? PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0) {
            for p in paths {
                try? plistData.write(to: URL(fileURLWithPath: p), options: .atomic)
            }
        }
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName("club.legitplayer.cpotify.prefsChanged" as CFString),
            nil, nil, true
        )
        #endif
    }

    private func currentSyncedLyricPair() -> (String, String) {
        guard !syncedLyrics.isEmpty else { return ("", "") }
        var activeIdx: Int? = nil
        for i in syncedLyrics.indices {
            let nextTime = i + 1 < syncedLyrics.count ? syncedLyrics[i + 1].time : Double.infinity
            if currentTime >= syncedLyrics[i].time && currentTime < nextTime {
                activeIdx = i
                break
            }
        }
        guard let idx = activeIdx else { return ("", "") }
        let cur = syncedLyrics[idx].text
        let nxt = idx + 1 < syncedLyrics.count ? syncedLyrics[idx + 1].text : ""
        return (cur, nxt)
    }

    private func publishTweakNowPlaying(force: Bool = false) {
        #if os(iOS)
        let (line, nextLine) = currentSyncedLyricPair()
        let tid = currentTrack?.id ?? ""
        if !force && line == lastPublishedLyricLine && tid == lastPublishedTrackId && isPlaying == lastPublishedPlaying {
            return
        }
        lastPublishedLyricLine = line
        lastPublishedTrackId = tid
        lastPublishedPlaying = isPlaying

        let payload: [String: Any] = [
            "is_playing": isPlaying,
            "track_id": tid,
            "title": currentTrack?.title ?? "",
            "artist": currentTrack?.artist ?? "",
            "artwork_url": currentTrack?.art ?? "",
            "canvas_url": currentCanvasURL ?? "",
            "lyric_line": line,
            "next_lyric_line": nextLine,
            "has_synced_lyrics": !syncedLyrics.isEmpty,
            "position_ms": Int(currentTime * 1000),
            "duration_ms": Int(duration * 1000),
            "updated_at": Date().timeIntervalSince1970
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return }
        let paths = [
            "/var/jb/var/mobile/Library/Caches/cpotify_nowplaying.json",
            "/tmp/cpotify_nowplaying.json"
        ]
        for p in paths {
            try? data.write(to: URL(fileURLWithPath: p), options: .atomic)
        }
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName("club.legitplayer.cpotify.nowplaying" as CFString),
            nil, nil, true
        )
        #endif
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
                self.publishTweakNowPlaying(force: false)
                if self.isPlaying && Date().timeIntervalSince(self.discordLastPushAt) > 300 {
                    self.updateDiscordRPC(force: true)
                }
            }
        }
    }

    // MARK: - Discord Social SDK OAuth2 PKCE + Headless Sessions RPC

    private static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    func startDiscordAuth() {
        discordError = nil
        discordAuthLoading = true
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let verifier = Self.base64URLEncode(Data(bytes))
        let challenge = Self.base64URLEncode(Data(SHA256.hash(data: Data(verifier.utf8))))
        let state = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        discordCodeVerifier = verifier
        discordOAuthState = state

        let queryItems = [
            URLQueryItem(name: "client_id", value: Self.discordAppId),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "openid sdk.social_layer_presence"),
            URLQueryItem(name: "redirect_uri", value: Self.discordRedirectUri),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
        ]

        #if os(iOS)
        var appComps = URLComponents(string: "discord://-/oauth2/authorize")
        appComps?.queryItems = queryItems
        var webComps = URLComponents(string: "https://discord.com/oauth2/authorize")
        webComps?.queryItems = queryItems
        if let appUrl = appComps?.url, UIApplication.shared.canOpenURL(appUrl) {
            UIApplication.shared.open(appUrl) { ok in
                if !ok, let webUrl = webComps?.url {
                    UIApplication.shared.open(webUrl)
                }
            }
        } else if let webUrl = webComps?.url {
            UIApplication.shared.open(webUrl)
        } else {
            discordAuthLoading = false
            discordError = "Не удалось собрать ссылку Discord"
        }
        #elseif os(macOS)
        var webComps = URLComponents(string: "https://discord.com/oauth2/authorize")
        webComps?.queryItems = queryItems
        guard let url = webComps?.url else {
            discordAuthLoading = false
            discordError = "Не удалось собрать ссылку Discord"
            return
        }
        NSWorkspace.shared.open(url)
        #endif
    }

    func handleIncomingURL(_ url: URL) {
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == "cpotify" {
            let host = url.host?.lowercased() ?? ""
            let pathId = url.pathComponents.dropFirst().first ?? ""
            if host == "jam", !pathId.isEmpty {
                jamJoinCode = pathId.uppercased()
                joinJamRoom(code: pathId.uppercased())
            } else if host == "track", !pathId.isEmpty {
                searchQuery = "spotify:track:\(pathId)"
                performSearch()
            }
            return
        }
        guard scheme == "discord-\(Self.discordAppId)" else { return }
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        let items = comps.queryItems ?? []
        if let err = items.first(where: { $0.name == "error" })?.value {
            discordAuthLoading = false
            discordError = "Discord: \(err)"
            return
        }
        guard let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            discordAuthLoading = false
            discordError = "Discord не вернул код авторизации"
            return
        }
        let verifier = discordCodeVerifier
        Task.detached {
            await self.exchangeDiscordCode(code: code, verifier: verifier)
        }
    }

    private func exchangeDiscordCode(code: String, verifier: String) async {
        guard let url = URL(string: "https://discord.com/api/v10/oauth2/token") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var bodyComps = URLComponents()
        bodyComps.queryItems = [
            URLQueryItem(name: "client_id", value: Self.discordAppId),
            URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "redirect_uri", value: Self.discordRedirectUri),
            URLQueryItem(name: "code_verifier", value: verifier),
        ]
        req.httpBody = bodyComps.percentEncodedQuery?.data(using: .utf8)

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
            guard status == 200, let access = json["access_token"] as? String else {
                let msg = (json["error_description"] as? String) ?? (json["error"] as? String) ?? "HTTP \(status)"
                await MainActor.run {
                    self.discordAuthLoading = false
                    self.discordError = "Ошибка токена Discord: \(msg)"
                }
                return
            }
            let refresh = json["refresh_token"] as? String ?? ""
            let expiresIn = json["expires_in"] as? Double ?? 604800
            let expiresAt = Date().timeIntervalSince1970 + expiresIn - 120

            UserDefaults.standard.set(access, forKey: "cp_discord_access")
            if !refresh.isEmpty { UserDefaults.standard.set(refresh, forKey: "cp_discord_refresh") }
            UserDefaults.standard.set(expiresAt, forKey: "cp_discord_expires")

            let uname = await self.fetchDiscordUsername(accessToken: access)
            await MainActor.run {
                self.discordAuthLoading = false
                self.discordError = nil
                self.discordConnected = true
                self.discordUsername = uname
                UserDefaults.standard.set(uname, forKey: "cp_discord_user")
                self.updateDiscordRPC(force: true)
            }
        } catch {
            await MainActor.run {
                self.discordAuthLoading = false
                self.discordError = "Сетевая ошибка Discord: \(error.localizedDescription)"
            }
        }
    }

    private func fetchDiscordUsername(accessToken: String) async -> String {
        guard let url = URL(string: "https://discord.com/api/v10/users/@me") else { return "Discord" }
        var req = URLRequest(url: url)
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "Discord" }
        return (json["global_name"] as? String) ?? (json["username"] as? String) ?? "Discord"
    }

    private func validDiscordAccessToken() async -> String? {
        let access = UserDefaults.standard.string(forKey: "cp_discord_access") ?? ""
        let refresh = UserDefaults.standard.string(forKey: "cp_discord_refresh") ?? ""
        let expiresAt = UserDefaults.standard.double(forKey: "cp_discord_expires")
        if !access.isEmpty && Date().timeIntervalSince1970 < expiresAt {
            return access
        }
        guard !refresh.isEmpty, let url = URL(string: "https://discord.com/api/v10/oauth2/token") else {
            return access.isEmpty ? nil : access
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var comps = URLComponents()
        comps.queryItems = [
            URLQueryItem(name: "client_id", value: Self.discordAppId),
            URLQueryItem(name: "grant_type", value: "refresh_token"),
            URLQueryItem(name: "refresh_token", value: refresh),
        ]
        req.httpBody = comps.percentEncodedQuery?.data(using: .utf8)
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let newAccess = json["access_token"] as? String else {
            return access.isEmpty ? nil : access
        }
        let newRefresh = json["refresh_token"] as? String ?? refresh
        let expiresIn = json["expires_in"] as? Double ?? 604800
        UserDefaults.standard.set(newAccess, forKey: "cp_discord_access")
        UserDefaults.standard.set(newRefresh, forKey: "cp_discord_refresh")
        UserDefaults.standard.set(Date().timeIntervalSince1970 + expiresIn - 120, forKey: "cp_discord_expires")
        return newAccess
    }

    func setDiscordRpcEnabled(_ enabled: Bool) {
        discordRpcEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "cp_discord_rpc_on")
        if enabled {
            updateDiscordRPC(force: true)
        } else {
            clearDiscordRPC()
        }
    }

    func setDiscordStatusDisplay(_ mode: Int) {
        let clamped = max(0, min(2, mode))
        discordStatusDisplay = clamped
        UserDefaults.standard.set(clamped, forKey: "cp_discord_status_display")
        updateDiscordRPC(force: true)
    }

    func setGhostMode(_ enabled: Bool) {
        ghostMode = enabled
        UserDefaults.standard.set(enabled, forKey: "cp_ghost_mode")
    }

    func setPrivateProfile(_ enabled: Bool) {
        privateProfile = enabled
        UserDefaults.standard.set(enabled, forKey: "cp_private_profile")
    }

    func cpotifyShareURL(for track: TrackItem) -> String {
        let rawId = track.uri.replacingOccurrences(of: "spotify:track:", with: "")
        if rawId.count == 22 {
            return "https://cpotify.legitplayer.club/track/\(rawId)"
        }
        return "https://cpotify.legitplayer.club/track/\(track.id)"
    }

    func disconnectDiscord() {
        clearDiscordRPC()
        UserDefaults.standard.removeObject(forKey: "cp_discord_access")
        UserDefaults.standard.removeObject(forKey: "cp_discord_refresh")
        UserDefaults.standard.removeObject(forKey: "cp_discord_expires")
        UserDefaults.standard.removeObject(forKey: "cp_discord_user")
        UserDefaults.standard.removeObject(forKey: "cp_discord_headless")
        discordHeadlessToken = nil
        discordConnected = false
        discordUsername = ""
        discordError = nil
    }

    func clearDiscordRPC() {
        guard let hToken = discordHeadlessToken, !hToken.isEmpty else { return }
        discordLastPlaying = false
        Task.detached {
            guard let access = await self.validDiscordAccessToken(),
                  let url = URL(string: "https://discord.com/api/v10/users/@me/headless-sessions/delete") else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["token": hToken])
            _ = try? await URLSession.shared.data(for: req)
        }
    }

    func updateDiscordRPC(force: Bool = false) {
        guard discordConnected && discordRpcEnabled else { return }
        guard let track = currentTrack, isPlaying else {
            clearDiscordRPC()
            return
        }
        if !force && track.id == discordLastTrackId && isPlaying == discordLastPlaying && Date().timeIntervalSince(discordLastPushAt) < 15 {
            return
        }
        discordLastTrackId = track.id
        discordLastPlaying = isPlaying
        discordLastPushAt = Date()

        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let startMs = max(0, nowMs - Int64(currentTime * 1000))
        let durMs = Int64(max(duration, track.durationSecs) * 1000)
        let endMs = durMs > 0 ? startMs + durMs : 0
        let existingToken = discordHeadlessToken
        let statusDisplayMode = discordStatusDisplay
        let artUrl = track.art
        let cachedAsset = discordExternalAssetCache[artUrl]

        Task.detached {
            guard let access = await self.validDiscordAccessToken() else { return }
            var largeImg = cachedAsset ?? ""
            if cachedAsset == nil && artUrl.hasPrefix("http") {
                if let extUrl = URL(string: "https://discord.com/api/v10/applications/\(Self.discordAppId)/external-assets") {
                    var extReq = URLRequest(url: extUrl)
                    extReq.httpMethod = "POST"
                    extReq.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
                    extReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    extReq.httpBody = try? JSONSerialization.data(withJSONObject: ["urls": [artUrl]])
                    if let (eData, eResp) = try? await URLSession.shared.data(for: extReq),
                       (eResp as? HTTPURLResponse)?.statusCode == 200,
                       let arr = try? JSONSerialization.jsonObject(with: eData) as? [[String: Any]],
                       let path = arr.first?["external_asset_path"] as? String, !path.isEmpty {
                        let resolvedImg = "mp:\(path)"
                        largeImg = resolvedImg
                        await MainActor.run { self.discordExternalAssetCache[artUrl] = resolvedImg }
                    }
                }
            }

            let safeDetails = track.title.count < 2 ? "\(track.title)  " : String(track.title.prefix(120))
            let safeState = track.artist.count < 2 ? "\(track.artist)  " : String(track.artist.prefix(120))
            #if os(iOS)
            let plat = "ios"
            #else
            let plat = "desktop"
            #endif
            var activity: [String: Any] = [
                "name": "Cpotify",
                "type": 2,
                "status_display_type": statusDisplayMode,
                "platform": plat,
                "created_at": nowMs,
                "application_id": Self.discordAppId,
                "details": safeDetails,
                "state": safeState,
            ]
            if endMs > startMs {
                activity["timestamps"] = ["start": startMs, "end": endMs]
            }
            if !largeImg.isEmpty {
                activity["assets"] = [
                    "large_image": largeImg,
                    "large_text": track.album.isEmpty ? "Cpotify" : String(track.album.prefix(120))
                ]
            }
            var body: [String: Any] = ["activities": [activity]]
            if let t = existingToken, !t.isEmpty {
                body["token"] = t
            }
            guard let hsUrl = URL(string: "https://discord.com/api/v10/users/@me/headless-sessions") else { return }
            var req = URLRequest(url: hsUrl)
            req.httpMethod = "POST"
            req.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            if let (data, resp) = try? await URLSession.shared.data(for: req) {
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if (200...299).contains(code),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let newTok = json["token"] as? String, !newTok.isEmpty {
                    await MainActor.run {
                        self.discordError = nil
                        self.discordHeadlessToken = newTok
                        UserDefaults.standard.set(newTok, forKey: "cp_discord_headless")
                    }
                } else if !(200...299).contains(code) {
                    var errText = String(data: data, encoding: .utf8) ?? ""
                    if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let errs = obj["errors"],
                       let edata = try? JSONSerialization.data(withJSONObject: errs),
                       let estr = String(data: edata, encoding: .utf8) {
                        errText = estr
                    }
                    await MainActor.run {
                        self.discordError = "RPC HTTP \(code): \(errText.prefix(260))"
                    }
                }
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
