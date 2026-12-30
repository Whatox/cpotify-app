import SwiftUI

extension Color {
    static let cpBg = Color(red: 0.078, green: 0.071, blue: 0.063)       // #141210
    static let cpSurface = Color(red: 0.118, green: 0.102, blue: 0.090)  // #1e1a17
    static let cpSurfaceHi = Color(red: 0.165, green: 0.145, blue: 0.129)// #2a2521
    static let cpBorder = Color(red: 0.208, green: 0.176, blue: 0.153)   // #352d27
    static let cpText = Color(red: 0.957, green: 0.925, blue: 0.902)     // #f4ece6
    static let cpMuted = Color(red: 0.722, green: 0.671, blue: 0.627)    // #b8aba0
    static let cpAccent = Color(red: 1.0, green: 0.549, blue: 0.341)     // #ff8c57
}

@main
struct CpotifyAppleApp: App {
    @StateObject private var store = CpotifyStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
        }
        #if os(macOS)
        .windowStyle(.hiddenTitleBar)
        #endif
    }
}

struct RootView: View {
    @EnvironmentObject var store: CpotifyStore

    var body: some View {
        ZStack {
            Color.cpBg.ignoresSafeArea()
            if store.isAuthenticated {
                MainShellView()
            } else {
                LoginView()
            }
        }
        .sheet(isPresented: $store.showNowPlaying) {
            NowPlayingSheet()
                .environmentObject(store)
        }
    }
}

struct LoginView: View {
    @EnvironmentObject var store: CpotifyStore

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            ZStack {
                RoundedRectangle(cornerRadius: 22)
                    .fill(Color.cpSurface)
                    .frame(width: 82, height: 82)
                    .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.cpBorder, lineWidth: 1))
                Text("C")
                    .font(.system(size: 44, weight: .black, design: .rounded))
                    .foregroundColor(.cpAccent)
            }
            Text("Cpotify")
                .font(.system(size: 32, weight: .bold))
                .foregroundColor(.cpText)
            Text("Подключи свой аккаунт Spotify, чтобы слушать библиотеку, плейлисты и тексты песен.")
                .font(.subheadline)
                .foregroundColor(.cpMuted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)

            if let err = store.authError {
                Text(err)
                    .font(.footnote)
                    .foregroundColor(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }

            Button {
                store.startLogin()
            } label: {
                HStack(spacing: 10) {
                    if store.authLoading {
                        ProgressView().tint(.black)
                    }
                    Text(store.authLoading ? "Ожидание входа..." : "Войти через Spotify")
                        .font(.headline)
                }
                .foregroundColor(Color(red: 0.2, green: 0.07, blue: 0.0))
                .frame(maxWidth: 280, minHeight: 50)
                .background(Color.cpAccent)
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(store.authLoading)

            Spacer()
            Text("cpotify.legitplayer.club")
                .font(.caption)
                .foregroundColor(.cpMuted.opacity(0.6))
                .padding(.bottom, 16)
        }
        .padding(24)
    }
}

struct MainShellView: View {
    @EnvironmentObject var store: CpotifyStore
    @State private var selectedTab = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            #if os(iOS)
            TabView(selection: $selectedTab) {
                NavigationStack { HomeTabView() }
                    .tabItem { Label("Главная", systemImage: "house.fill") }
                    .tag(0)
                NavigationStack { SearchTabView() }
                    .tabItem { Label("Поиск", systemImage: "magnifyingglass") }
                    .tag(1)
                NavigationStack { LibraryTabView() }
                    .tabItem { Label("Медиатека", systemImage: "music.note.list") }
                    .tag(2)
            }
            .tint(.cpAccent)
            #else
            NavigationSplitView {
                List(selection: $selectedTab) {
                    Label("Главная", systemImage: "house.fill").tag(0)
                    Label("Поиск", systemImage: "magnifyingglass").tag(1)
                    Label("Медиатека", systemImage: "music.note.list").tag(2)
                }
                .listStyle(.sidebar)
                .navigationTitle("Cpotify")
            } detail: {
                NavigationStack {
                    if selectedTab == 0 { HomeTabView() }
                    else if selectedTab == 1 { SearchTabView() }
                    else { LibraryTabView() }
                }
            }
            .tint(.cpAccent)
            #endif

            if store.currentTrack != nil {
                MiniPlayerBar()
                    #if os(iOS)
                    .padding(.bottom, 56)
                    #else
                    .padding(.bottom, 12)
                    #endif
                    .padding(.horizontal, 12)
            }
        }
    }
}

struct HomeTabView: View {
    @EnvironmentObject var store: CpotifyStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(store.user?.name ?? "Cpotify")
                            .font(.title.bold())
                            .foregroundColor(.cpText)
                        Text("Твоя музыка Spotify")
                            .font(.subheadline)
                            .foregroundColor(.cpMuted)
                    }
                    Spacer()
                    Button {
                        store.loadHome()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundColor(.cpMuted)
                            .padding(10)
                            .background(Color.cpSurface)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    Button {
                        store.logout()
                    } label: {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                            .foregroundColor(.cpMuted)
                            .padding(10)
                            .background(Color.cpSurface)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }

                if store.homeLoading && store.likedTracks.isEmpty {
                    ProgressView("Загружаем медиатеку...")
                        .frame(maxWidth: .infinity, minHeight: 160)
                }

                if !store.playlists.isEmpty {
                    Text("Плейлисты")
                        .font(.title3.bold())
                        .foregroundColor(.cpText)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(store.playlists) { pl in
                                NavigationLink(destination: PlaylistDetailView(playlist: pl)) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        CoverImage(url: pl.art, size: 132, radius: 14)
                                        Text(pl.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundColor(.cpText)
                                            .lineLimit(1)
                                        Text(pl.owner.isEmpty ? "Spotify" : pl.owner)
                                            .font(.caption)
                                            .foregroundColor(.cpMuted)
                                            .lineLimit(1)
                                    }
                                    .frame(width: 132)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                if !store.recentTracks.isEmpty {
                    Text("Недавние")
                        .font(.title3.bold())
                        .foregroundColor(.cpText)
                    VStack(spacing: 8) {
                        ForEach(store.recentTracks.prefix(10)) { tr in
                            TrackRow(track: tr, list: store.recentTracks)
                        }
                    }
                }

                if !store.likedTracks.isEmpty {
                    Text("Любимые треки (\(store.likedTracks.count))")
                        .font(.title3.bold())
                        .foregroundColor(.cpText)
                    LazyVStack(spacing: 8) {
                        ForEach(store.likedTracks) { tr in
                            TrackRow(track: tr, list: store.likedTracks)
                        }
                    }
                }
            }
            .padding(18)
            .padding(.bottom, 90)
        }
        .background(Color.cpBg)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

struct SearchTabView: View {
    @EnvironmentObject var store: CpotifyStore

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundColor(.cpMuted)
                TextField("Поиск треков и плейлистов...", text: $store.searchQuery)
                    .textFieldStyle(.plain)
                    .foregroundColor(.cpText)
                    .onSubmit { store.performSearch() }
                if !store.searchQuery.isEmpty {
                    Button {
                        store.searchQuery = ""
                        store.searchTracks = []
                        store.searchPlaylists = []
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundColor(.cpMuted)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
            .background(Color.cpSurface)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.cpBorder, lineWidth: 1))
            .padding(.horizontal, 16)
            .padding(.top, 12)

            if store.searchLoading {
                ProgressView().padding(.top, 32)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(store.searchTracks) { tr in
                            TrackRow(track: tr, list: store.searchTracks)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 90)
                }
            }
        }
        .background(Color.cpBg)
        .navigationTitle("Поиск")
    }
}

struct LibraryTabView: View {
    @EnvironmentObject var store: CpotifyStore

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(store.playlists) { pl in
                    NavigationLink(destination: PlaylistDetailView(playlist: pl)) {
                        HStack(spacing: 12) {
                            CoverImage(url: pl.art, size: 54, radius: 10)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(pl.title)
                                    .font(.body.weight(.semibold))
                                    .foregroundColor(.cpText)
                                    .lineLimit(1)
                                Text(pl.owner.isEmpty ? "Spotify" : pl.owner)
                                    .font(.caption)
                                    .foregroundColor(.cpMuted)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundColor(.cpMuted)
                        }
                        .padding(10)
                        .background(Color.cpSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
            .padding(.bottom, 90)
        }
        .background(Color.cpBg)
        .navigationTitle("Медиатека")
    }
}

struct PlaylistDetailView: View {
    @EnvironmentObject var store: CpotifyStore
    let playlist: PlaylistItem
    @State private var tracks: [TrackItem] = []
    @State private var title: String = ""
    @State private var owner: String = ""
    @State private var art: String = ""
    @State private var loading = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 16) {
                    CoverImage(url: art.isEmpty ? playlist.art : art, size: 112, radius: 16)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(title.isEmpty ? playlist.title : title)
                            .font(.title2.bold())
                            .foregroundColor(.cpText)
                        Text(owner.isEmpty ? playlist.owner : owner)
                            .font(.subheadline)
                            .foregroundColor(.cpMuted)
                        HStack(spacing: 10) {
                            Button {
                                if let first = tracks.first {
                                    store.play(track: first, in: tracks)
                                }
                            } label: {
                                Label("Слушать", systemImage: "play.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(Color(red: 0.2, green: 0.07, blue: 0.0))
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 8)
                                    .background(Color.cpAccent)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            Button {
                                let shuf = tracks.shuffled()
                                if let first = shuf.first {
                                    store.play(track: first, in: shuf)
                                }
                            } label: {
                                Image(systemName: "shuffle")
                                    .foregroundColor(.cpText)
                                    .padding(9)
                                    .background(Color.cpSurfaceHi)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.top, 4)
                    }
                    Spacer()
                }

                if loading {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    LazyVStack(spacing: 8) {
                        ForEach(tracks) { tr in
                            TrackRow(track: tr, list: tracks)
                        }
                    }
                }
            }
            .padding(16)
            .padding(.bottom, 90)
        }
        .background(Color.cpBg)
        .task {
            let uri = playlist.uri
            let res = await Task.detached { CpotifyFFI.fetchPlaylist(uri) }.value
            loading = false
            if let res, res.ok {
                title = res.title ?? playlist.title
                owner = res.owner ?? playlist.owner
                art = res.art ?? playlist.art
                tracks = res.tracks ?? []
            }
        }
    }
}

struct TrackRow: View {
    @EnvironmentObject var store: CpotifyStore
    let track: TrackItem
    let list: [TrackItem]

    var isCurrent: Bool { store.currentTrack?.uri == track.uri }

    var body: some View {
        Button {
            store.play(track: track, in: list)
        } label: {
            HStack(spacing: 12) {
                CoverImage(url: track.art, size: 46, radius: 9)
                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title)
                        .font(.body.weight(isCurrent ? .bold : .medium))
                        .foregroundColor(isCurrent ? .cpAccent : .cpText)
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.caption)
                        .foregroundColor(.cpMuted)
                        .lineLimit(1)
                }
                Spacer()
                Text(formatSecs(track.durationSecs))
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.cpMuted)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(isCurrent ? Color.cpSurfaceHi : Color.cpSurface)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

struct MiniPlayerBar: View {
    @EnvironmentObject var store: CpotifyStore

    var body: some View {
        if let tr = store.currentTrack {
            HStack(spacing: 12) {
                CoverImage(url: tr.art, size: 42, radius: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.cpText)
                        .lineLimit(1)
                    Text(store.playbackError ?? (store.isBuffering ? "Загрузка..." : tr.artist))
                        .font(.caption)
                        .foregroundColor(store.playbackError != nil ? .red : .cpMuted)
                        .lineLimit(1)
                }
                Spacer()
                if store.isBuffering {
                    ProgressView().tint(.cpAccent)
                } else {
                    Button { store.togglePlayPause() } label: {
                        Image(systemName: store.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title3)
                            .foregroundColor(.cpText)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                }
                Button { store.playNext() } label: {
                    Image(systemName: "forward.fill")
                        .font(.body)
                        .foregroundColor(.cpMuted)
                        .frame(width: 32, height: 36)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color.cpSurfaceHi)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.cpBorder, lineWidth: 1))
            .shadow(color: .black.opacity(0.4), radius: 14, y: 6)
            .onTapGesture { store.showNowPlaying = true }
        }
    }
}

struct NowPlayingSheet: View {
    @EnvironmentObject var store: CpotifyStore
    @State private var showLyrics = false

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Button {
                    store.showNowPlaying = false
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.headline)
                        .foregroundColor(.cpMuted)
                        .padding(10)
                        .background(Color.cpSurface)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                Spacer()
                Text("Сейчас играет")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.cpMuted)
                Spacer()
                Button {
                    withAnimation { showLyrics.toggle() }
                } label: {
                    Image(systemName: "quote.bubble.fill")
                        .foregroundColor(showLyrics ? .cpAccent : .cpMuted)
                        .padding(10)
                        .background(Color.cpSurface)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }

            if let tr = store.currentTrack {
                if showLyrics {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            if !store.syncedLyrics.isEmpty {
                                ForEach(store.syncedLyrics) { line in
                                    let active = isLineActive(line)
                                    Text(line.text)
                                        .font(active ? .title3.bold() : .body)
                                        .foregroundColor(active ? .cpText : .cpMuted.opacity(0.65))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .onTapGesture { store.seek(to: line.time) }
                                }
                            } else if !store.plainLyrics.isEmpty {
                                Text(store.plainLyrics)
                                    .font(.body)
                                    .foregroundColor(.cpText)
                            } else {
                                Text("Текст песни не найден")
                                    .foregroundColor(.cpMuted)
                            }
                        }
                        .padding(8)
                    }
                    .frame(maxHeight: 340)
                } else {
                    CoverImage(url: tr.art, size: 260, radius: 22)
                        .padding(.top, 10)
                }

                VStack(spacing: 4) {
                    Text(tr.title)
                        .font(.title2.bold())
                        .foregroundColor(.cpText)
                        .lineLimit(1)
                    Text(tr.artist)
                        .font(.body)
                        .foregroundColor(.cpMuted)
                        .lineLimit(1)
                }

                VStack(spacing: 6) {
                    Slider(
                        value: Binding(
                            get: { store.currentTime },
                            set: { store.seek(to: $0) }
                        ),
                        in: 0...max(store.duration, 1)
                    )
                    .tint(.cpAccent)
                    HStack {
                        Text(formatSecs(store.currentTime))
                        Spacer()
                        Text(formatSecs(store.duration))
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.cpMuted)
                }

                HStack(spacing: 34) {
                    Button { store.playPrev() } label: {
                        Image(systemName: "backward.fill").font(.title2).foregroundColor(.cpText)
                    }
                    .buttonStyle(.plain)

                    Button { store.togglePlayPause() } label: {
                        ZStack {
                            Circle().fill(Color.cpAccent).frame(width: 66, height: 66)
                            if store.isBuffering {
                                ProgressView().tint(.black)
                            } else {
                                Image(systemName: store.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.title)
                                    .foregroundColor(Color(red: 0.2, green: 0.07, blue: 0.0))
                            }
                        }
                    }
                    .buttonStyle(.plain)

                    Button { store.playNext() } label: {
                        Image(systemName: "forward.fill").font(.title2).foregroundColor(.cpText)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 6)
            }
            Spacer()
        }
        .padding(22)
        .background(Color.cpBg.ignoresSafeArea())
    }

    private func isLineActive(_ line: LyricLine) -> Bool {
        guard let idx = store.syncedLyrics.firstIndex(of: line) else { return false }
        let nextTime = idx + 1 < store.syncedLyrics.count ? store.syncedLyrics[idx + 1].time : Double.infinity
        return store.currentTime >= line.time && store.currentTime < nextTime
    }
}

struct CoverImage: View {
    let url: String
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        AsyncImage(url: URL(string: url)) { img in
            img.resizable().scaledToFill()
        } placeholder: {
            ZStack {
                Color.cpSurfaceHi
                Image(systemName: "music.note").foregroundColor(.cpMuted)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius))
    }
}

func formatSecs(_ secs: Double) -> String {
    let total = max(0, Int(secs.rounded()))
    return String(format: "%d:%02d", total / 60, total % 60)
}
