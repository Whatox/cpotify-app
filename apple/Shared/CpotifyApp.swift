import SwiftUI

extension Color {
    static let cpBg = Color(red: 0.067, green: 0.063, blue: 0.071)
    static let cpGlass = Color.white.opacity(0.065)
    static let cpGlassHi = Color.white.opacity(0.11)
    static let cpRim = Color.white.opacity(0.11)
    static let cpText = Color(red: 0.96, green: 0.95, blue: 0.95)
    static let cpMuted = Color.white.opacity(0.56)
    static let cpAccent = Color(red: 1.0, green: 0.49, blue: 0.27)
}

struct CpotifyEmblem: View {
    var size: CGFloat = 44

    var body: some View {
        ZStack {
            Circle()
                .trim(from: 0.11, to: 0.89)
                .stroke(Color.cpAccent, style: StrokeStyle(lineWidth: size * 0.12, lineCap: .round))
                .rotationEffect(.degrees(0))
                .frame(width: size * 0.72, height: size * 0.72)
            HStack(spacing: size * 0.06) {
                Capsule().fill(Color.cpAccent).frame(width: size * 0.09, height: size * 0.26)
                Capsule().fill(Color.cpAccent).frame(width: size * 0.09, height: size * 0.40)
                Capsule().fill(Color.cpAccent).frame(width: size * 0.09, height: size * 0.28)
            }
            .offset(x: size * 0.03)
        }
        .frame(width: size, height: size)
    }
}

struct AmbientBackdrop: View {
    let artURL: String?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.cpBg
                if let artURL, !artURL.isEmpty, let u = URL(string: artURL) {
                    AsyncImage(url: u) { img in
                        img.resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .blur(radius: 64)
                            .opacity(0.32)
                            .scaleEffect(1.25)
                            .clipped()
                    } placeholder: {
                        EmptyView()
                    }
                    .animation(.easeInOut(duration: 0.6), value: artURL)
                } else {
                    RadialGradient(
                        colors: [Color.cpAccent.opacity(0.18), Color.clear],
                        center: .top,
                        startRadius: 20,
                        endRadius: 420
                    )
                }
                LinearGradient(
                    colors: [Color.black.opacity(0.25), Color.black.opacity(0.74)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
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
            AmbientBackdrop(artURL: store.currentTrack?.art)
            if store.isAuthenticated {
                MainShellView()
            } else {
                LoginView()
            }
        }
        #if os(iOS)
        .sheet(isPresented: Binding(
            get: { store.oauthSheetURL != nil },
            set: { if !$0 { store.oauthSheetURL = nil; store.authLoading = false } }
        )) {
            if let url = store.oauthSheetURL {
                SafariAuthSheet(url: url)
                    .ignoresSafeArea()
            }
        }
        #endif
        .sheet(isPresented: $store.showNowPlaying) {
            NowPlayingSheet()
                .environmentObject(store)
        }
    }
}

struct LoginView: View {
    @EnvironmentObject var store: CpotifyStore

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            VStack(spacing: 18) {
                ZStack {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(Color.cpGlass)
                        .frame(width: 88, height: 88)
                        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.cpRim, lineWidth: 1))
                    CpotifyEmblem(size: 56)
                }

                VStack(spacing: 8) {
                    Text("Вход в Cpotify")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundColor(.cpText)
                    Text("Подключи Spotify, чтобы слушать библиотеку, плейлисты и синхронизированные тексты.")
                        .font(.subheadline)
                        .foregroundColor(.cpMuted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 8)
                }

                if let err = store.authError {
                    Text(err)
                        .font(.footnote)
                        .foregroundColor(.red.opacity(0.9))
                        .multilineTextAlignment(.center)
                }

                Button {
                    store.startLogin()
                } label: {
                    HStack(spacing: 10) {
                        if store.authLoading {
                            ProgressView().tint(.black)
                        }
                        Text(store.authLoading ? "Подключаем Spotify..." : "Войти через Spotify")
                            .font(.headline)
                    }
                    .foregroundColor(Color(red: 0.16, green: 0.06, blue: 0.0))
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Color.cpAccent)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(store.authLoading)
                .padding(.top, 4)
            }
            .padding(26)
            .frame(maxWidth: 360)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(Color.cpRim, lineWidth: 1))

            Spacer()
            Text("cpotify.legitplayer.club")
                .font(.caption)
                .foregroundColor(.cpMuted.opacity(0.65))
                .padding(.bottom, 16)
        }
        .padding(20)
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
                    .padding(.bottom, 58)
                    #else
                    .padding(.bottom, 14)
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
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 12) {
                    if let av = store.user?.avatar, !av.isEmpty {
                        CoverImage(url: av, size: 42, radius: 21)
                    } else {
                        CpotifyEmblem(size: 36)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.user?.name ?? "Cpotify")
                            .font(.title2.bold())
                            .foregroundColor(.cpText)
                        Text("Медиатека Spotify")
                            .font(.caption)
                            .foregroundColor(.cpMuted)
                    }
                    Spacer()
                    Button { store.loadHome() } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline)
                            .foregroundColor(.cpText.opacity(0.8))
                            .frame(width: 36, height: 36)
                            .background(Color.cpGlass, in: Circle())
                            .overlay(Circle().stroke(Color.cpRim, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    Button { store.logout() } label: {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                            .font(.subheadline)
                            .foregroundColor(.cpText.opacity(0.8))
                            .frame(width: 36, height: 36)
                            .background(Color.cpGlass, in: Circle())
                            .overlay(Circle().stroke(Color.cpRim, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                if store.homeLoading && store.likedTracks.isEmpty {
                    ProgressView("Загружаем медиатеку...")
                        .frame(maxWidth: .infinity, minHeight: 160)
                }

                if !store.playlists.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Ваши плейлисты")
                            .font(.title3.bold())
                            .foregroundColor(.cpText)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 14) {
                                ForEach(store.playlists) { pl in
                                    NavigationLink(destination: PlaylistDetailView(playlist: pl)) {
                                        VStack(alignment: .leading, spacing: 7) {
                                            CoverImage(url: pl.art, size: 138, radius: 16)
                                                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.cpRim, lineWidth: 0.7))
                                            Text(pl.title)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundColor(.cpText)
                                                .lineLimit(1)
                                            Text(pl.owner.isEmpty ? "Spotify" : pl.owner)
                                                .font(.caption)
                                                .foregroundColor(.cpMuted)
                                                .lineLimit(1)
                                        }
                                        .frame(width: 138)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }

                if !store.recentTracks.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Недавние")
                            .font(.title3.bold())
                            .foregroundColor(.cpText)
                        VStack(spacing: 8) {
                            ForEach(store.recentTracks.prefix(8)) { tr in
                                TrackRow(track: tr, list: store.recentTracks)
                            }
                        }
                    }
                }

                if !store.likedTracks.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Любимые треки · \(store.likedTracks.count)")
                            .font(.title3.bold())
                            .foregroundColor(.cpText)
                        LazyVStack(spacing: 8) {
                            ForEach(store.likedTracks) { tr in
                                TrackRow(track: tr, list: store.likedTracks)
                            }
                        }
                    }
                }
            }
            .padding(18)
            .padding(.bottom, 100)
        }
        .background(Color.clear)
        .scrollContentBackground(.hidden)
        #if os(iOS)
        .toolbarBackground(.hidden, for: .navigationBar)
        #endif
    }
}

struct SearchTabView: View {
    @EnvironmentObject var store: CpotifyStore

    var body: some View {
        VStack(spacing: 14) {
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
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(Color.cpRim, lineWidth: 1))
            .padding(.horizontal, 16)
            .padding(.top, 10)

            if store.searchLoading {
                ProgressView().padding(.top, 36)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(store.searchTracks) { tr in
                            TrackRow(track: tr, list: store.searchTracks)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 100)
                }
            }
        }
        .background(Color.clear)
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
                            CoverImage(url: pl.art, size: 54, radius: 12)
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
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.cpMuted)
                        }
                        .padding(10)
                        .background(Color.cpGlass, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.cpRim, lineWidth: 0.7))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
            .padding(.bottom, 100)
        }
        .background(Color.clear)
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
        ZStack {
            AmbientBackdrop(artURL: art.isEmpty ? playlist.art : art)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 16) {
                        CoverImage(url: art.isEmpty ? playlist.art : art, size: 118, radius: 18)
                            .shadow(color: .black.opacity(0.4), radius: 16, y: 8)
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
                                        .foregroundColor(Color(red: 0.16, green: 0.06, blue: 0.0))
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 9)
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
                                        .frame(width: 36, height: 36)
                                        .background(Color.cpGlassHi, in: Circle())
                                        .overlay(Circle().stroke(Color.cpRim, lineWidth: 1))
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
                .padding(.bottom, 100)
            }
        }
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
                CoverImage(url: track.art, size: 46, radius: 10)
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
            .background(isCurrent ? Color.cpGlassHi : Color.cpGlass, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isCurrent ? Color.cpAccent.opacity(0.45) : Color.cpRim.opacity(0.6), lineWidth: 0.8)
            )
        }
        .buttonStyle(.plain)
    }
}

struct MiniPlayerBar: View {
    @EnvironmentObject var store: CpotifyStore

    var body: some View {
        if let tr = store.currentTrack {
            HStack(spacing: 12) {
                CoverImage(url: tr.art, size: 42, radius: 10)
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
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.cpRim, lineWidth: 1))
            .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
            .onTapGesture { store.showNowPlaying = true }
        }
    }
}

struct NowPlayingSheet: View {
    @EnvironmentObject var store: CpotifyStore
    @State private var showLyrics = false

    var body: some View {
        ZStack {
            AmbientBackdrop(artURL: store.currentTrack?.art)

            VStack(spacing: 18) {
                HStack {
                    Button {
                        store.showNowPlaying = false
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.headline)
                            .foregroundColor(.cpText)
                            .frame(width: 38, height: 38)
                            .background(Color.cpGlass, in: Circle())
                            .overlay(Circle().stroke(Color.cpRim, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Text(showLyrics ? "Караоке" : "Сейчас играет")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.cpMuted)
                    Spacer()
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            showLyrics.toggle()
                        }
                    } label: {
                        Image(systemName: "quote.bubble.fill")
                            .foregroundColor(showLyrics ? .cpAccent : .cpText)
                            .frame(width: 38, height: 38)
                            .background(showLyrics ? Color.cpAccent.opacity(0.2) : Color.cpGlass, in: Circle())
                            .overlay(Circle().stroke(showLyrics ? Color.cpAccent.opacity(0.5) : Color.cpRim, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                if let tr = store.currentTrack {
                    if showLyrics {
                        ScrollViewReader { proxy in
                            ScrollView(showsIndicators: false) {
                                VStack(alignment: .leading, spacing: 16) {
                                    if !store.syncedLyrics.isEmpty {
                                        ForEach(store.syncedLyrics) { line in
                                            let active = isLineActive(line)
                                            Text(line.text)
                                                .font(active ? .title2.bold() : .title3.weight(.medium))
                                                .foregroundColor(active ? .white : .white.opacity(0.36))
                                                .scaleEffect(active ? 1.02 : 1.0, anchor: .leading)
                                                .animation(.easeOut(duration: 0.2), value: active)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .id(line.id)
                                                .onTapGesture { store.seek(to: line.time) }
                                        }
                                    } else if !store.plainLyrics.isEmpty {
                                        Text(store.plainLyrics)
                                            .font(.title3)
                                            .foregroundColor(.cpText.opacity(0.9))
                                    } else {
                                        Text("Текст песни не найден")
                                            .foregroundColor(.cpMuted)
                                            .frame(maxWidth: .infinity, minHeight: 220)
                                    }
                                }
                                .padding(.vertical, 24)
                            }
                            .onChange(of: activeLineId) { newId in
                                if let newId {
                                    withAnimation(.easeInOut(duration: 0.35)) {
                                        proxy.scrollTo(newId, anchor: .center)
                                    }
                                }
                            }
                        }
                        .frame(maxHeight: 360)
                    } else {
                        CoverImage(url: tr.art, size: 280, radius: 24)
                            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.cpRim, lineWidth: 1))
                            .shadow(color: .black.opacity(0.55), radius: 28, y: 14)
                            .padding(.top, 12)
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

                    HStack(spacing: 36) {
                        Button { store.playPrev() } label: {
                            Image(systemName: "backward.fill")
                                .font(.title2)
                                .foregroundColor(.cpText)
                        }
                        .buttonStyle(.plain)

                        Button { store.togglePlayPause() } label: {
                            ZStack {
                                Circle()
                                    .fill(Color.cpGlassHi)
                                    .frame(width: 72, height: 72)
                                    .overlay(Circle().stroke(Color.cpRim, lineWidth: 1.2))
                                if store.isBuffering {
                                    ProgressView().tint(.cpAccent)
                                } else {
                                    Image(systemName: store.isPlaying ? "pause.fill" : "play.fill")
                                        .font(.title)
                                        .foregroundColor(.cpText)
                                }
                            }
                        }
                        .buttonStyle(.plain)

                        Button { store.playNext() } label: {
                            Image(systemName: "forward.fill")
                                .font(.title2)
                                .foregroundColor(.cpText)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 6)
                }
                Spacer()
            }
            .padding(22)
        }
    }

    private var activeLineId: UUID? {
        store.syncedLyrics.first(where: { isLineActive($0) })?.id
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
                Color.cpGlassHi
                Image(systemName: "music.note").foregroundColor(.cpMuted)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

func formatSecs(_ secs: Double) -> String {
    let total = max(0, Int(secs.rounded()))
    return String(format: "%d:%02d", total / 60, total % 60)
}
