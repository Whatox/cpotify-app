import SwiftUI

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

extension Color {
    static let cpBg = Color(red: 0.067, green: 0.063, blue: 0.071)
    static let cpGlass = Color.white.opacity(0.065)
    static let cpGlassHi = Color.white.opacity(0.11)
    static let cpRim = Color.white.opacity(0.11)
    static let cpText = Color(red: 0.96, green: 0.95, blue: 0.95)
    static let cpMuted = Color.white.opacity(0.56)
    static let cpAccent = Color(red: 1.0, green: 0.49, blue: 0.27)
}

func copyToClipboard(_ text: String) {
    #if os(iOS)
    UIPasteboard.general.string = text
    #elseif os(macOS)
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    #endif
}

struct CpotifyEmblem: View {
    var size: CGFloat = 44

    var body: some View {
        ZStack {
            Circle()
                .trim(from: 0.11, to: 0.89)
                .stroke(Color.cpAccent, style: StrokeStyle(lineWidth: size * 0.12, lineCap: .round))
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
                SafariAuthSheet(url: url).ignoresSafeArea()
            }
        }
        #endif
        .sheet(isPresented: $store.showNowPlaying) {
            NowPlayingSheet().environmentObject(store)
        }
        .sheet(isPresented: $store.showRecap) {
            YearRecapSheet().environmentObject(store)
        }
        .sheet(isPresented: $store.showDevices) {
            DevicesSheet().environmentObject(store)
        }
        .sheet(isPresented: $store.showSettings) {
            SettingsSheet().environmentObject(store)
        }
        .onOpenURL { url in
            store.handleIncomingURL(url)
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
                    Text("Подключи Spotify, чтобы слушать библиотеку, Мою волну, Jam и итоги года.")
                        .font(.subheadline)
                        .foregroundColor(.cpMuted)
                        .multilineTextAlignment(.center)
                }

                if let err = store.authError {
                    Text(err).font(.footnote).foregroundColor(.red.opacity(0.9)).multilineTextAlignment(.center)
                }

                Button {
                    store.startLogin()
                } label: {
                    HStack(spacing: 10) {
                        if store.authLoading { ProgressView().tint(.black) }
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
                NavigationStack { JamTabView() }
                    .tabItem { Label("Jam", systemImage: "person.2.wave.2.fill") }
                    .tag(2)
                NavigationStack { LibraryTabView() }
                    .tabItem { Label("Медиатека", systemImage: "music.note.list") }
                    .tag(3)
            }
            .tint(.cpAccent)
            #else
            NavigationSplitView {
                List(selection: $selectedTab) {
                    Label("Главная", systemImage: "house.fill").tag(0)
                    Label("Поиск", systemImage: "magnifyingglass").tag(1)
                    Label("Jam", systemImage: "person.2.wave.2.fill").tag(2)
                    Label("Медиатека", systemImage: "music.note.list").tag(3)
                }
                .listStyle(.sidebar)
                .navigationTitle("Cpotify")
            } detail: {
                NavigationStack {
                    if selectedTab == 0 { HomeTabView() }
                    else if selectedTab == 1 { SearchTabView() }
                    else if selectedTab == 2 { JamTabView() }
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
            VStack(alignment: .leading, spacing: 22) {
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
                    Button { store.showDevices = true } label: {
                        Image(systemName: "hifispeaker.2.fill")
                            .font(.subheadline)
                            .foregroundColor(store.connectDevices.count > 1 ? .cpAccent : .cpText.opacity(0.8))
                            .frame(width: 36, height: 36)
                            .background(Color.cpGlass, in: Circle())
                            .overlay(Circle().stroke(Color.cpRim, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    Button { store.showSettings = true } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "gearshape.fill")
                                .font(.subheadline)
                                .foregroundColor(.cpText.opacity(0.8))
                                .frame(width: 36, height: 36)
                                .background(Color.cpGlass, in: Circle())
                                .overlay(Circle().stroke(Color.cpRim, lineWidth: 1))
                            if store.iosUpdateAvailable {
                                Circle().fill(Color.cpAccent).frame(width: 9, height: 9).offset(x: -1, y: 1)
                            }
                        }
                    }
                    .buttonStyle(.plain)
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

                // My Wave + Year Recap hero cards
                HStack(spacing: 12) {
                    Button {
                        store.startMyWave()
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: "waveform.path.ecg")
                                    .font(.title3)
                                    .foregroundColor(.cpAccent)
                                Spacer()
                                if store.waveLoading { ProgressView().tint(.cpAccent) }
                            }
                            Text("Моя волна")
                                .font(.headline.bold())
                                .foregroundColor(.cpText)
                            Text("Под твой вкус")
                                .font(.caption)
                                .foregroundColor(.cpMuted)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            LinearGradient(
                                colors: [Color.cpAccent.opacity(0.24), Color.cpGlass],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                        )
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.cpAccent.opacity(0.4), lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Button {
                        store.showRecap = true
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Image(systemName: "sparkles")
                                .font(.title3)
                                .foregroundColor(.yellow)
                            Text("Итоги года")
                                .font(.headline.bold())
                                .foregroundColor(.cpText)
                            Text("\(store.totalListenedMinutes) мин · Топ")
                                .font(.caption)
                                .foregroundColor(.cpMuted)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            LinearGradient(
                                colors: [Color.purple.opacity(0.28), Color.cpGlass],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                        )
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.purple.opacity(0.42), lineWidth: 1))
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

struct JamTabView: View {
    @EnvironmentObject var store: CpotifyStore
    @State private var copiedHint = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Cpotify Jam")
                            .font(.title.bold())
                            .foregroundColor(.cpText)
                        Text("Совместное прослушивание с ПК и телефона")
                            .font(.subheadline)
                            .foregroundColor(.cpMuted)
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        Circle()
                            .fill(store.jamConnected ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        Text(store.jamConnected ? "Онлайн" : "Подключение...")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.cpMuted)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.cpGlass, in: Capsule())
                }

                if let err = store.jamError {
                    Text(err)
                        .font(.footnote)
                        .foregroundColor(.red)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.red.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
                }

                if let room = store.jamRoom {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Код комнаты")
                                    .font(.caption)
                                    .foregroundColor(.cpMuted)
                                Text(room.code)
                                    .font(.system(size: 28, weight: .bold, design: .monospaced))
                                    .foregroundColor(.cpAccent)
                            }
                            Spacer()
                            Button {
                                copyToClipboard("https://cpotify.legitplayer.club/jam/\(room.code)")
                                copiedHint = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copiedHint = false }
                            } label: {
                                Text(copiedHint ? "Скопировано" : "Ссылка")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.cpText)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(Color.cpGlassHi, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            Button {
                                copyToClipboard(room.code)
                                copiedHint = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copiedHint = false }
                            } label: {
                                Text("Код")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.cpText)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(Color.cpGlassHi, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(16)
                        .background(Color.cpGlass, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.cpRim, lineWidth: 1))

                        if let jtr = room.current_track {
                            HStack(spacing: 12) {
                                CoverImage(url: jtr.artwork_url ?? "", size: 52, radius: 10)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(jtr.title).font(.headline).foregroundColor(.cpText).lineLimit(1)
                                    Text(jtr.artist).font(.caption).foregroundColor(.cpMuted).lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: room.is_playing ? "waveform" : "pause.fill")
                                    .foregroundColor(.cpAccent)
                            }
                            .padding(12)
                            .background(Color.cpGlass, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Участники · \(room.members.count)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.cpMuted)
                            ForEach(room.members) { m in
                                HStack(spacing: 10) {
                                    CoverImage(url: m.avatar_url ?? "", size: 32, radius: 16)
                                    Text(m.username).font(.subheadline.weight(.medium)).foregroundColor(.cpText)
                                    Spacer()
                                    if m.is_host {
                                        Text("Хост")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundColor(.cpAccent)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(Color.cpAccent.opacity(0.18), in: Capsule())
                                    }
                                }
                                .padding(10)
                                .background(Color.cpGlass, in: RoundedRectangle(cornerRadius: 12))
                            }
                        }

                        Button {
                            if store.jamIsHost { store.endJamRoom() } else { store.leaveJamRoom() }
                        } label: {
                            Text(store.jamIsHost ? "Завершить Jam" : "Выйти из Jam")
                                .font(.headline)
                                .foregroundColor(.red)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(Color.red.opacity(0.14), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    VStack(spacing: 14) {
                        Button {
                            store.createJamRoom()
                        } label: {
                            Label("Создать комнату Jam", systemImage: "plus.circle.fill")
                                .font(.headline)
                                .foregroundColor(Color(red: 0.16, green: 0.06, blue: 0.0))
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .background(Color.cpAccent, in: Capsule())
                        }
                        .buttonStyle(.plain)

                        HStack(spacing: 10) {
                            TextField("Код комнаты (например EB6BQK)", text: $store.jamJoinCode)
                                .textFieldStyle(.plain)
                                .foregroundColor(.cpText)
                                .padding(12)
                                .background(Color.cpGlass, in: RoundedRectangle(cornerRadius: 14))
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.cpRim, lineWidth: 1))
                            Button {
                                store.joinJamRoom(code: store.jamJoinCode)
                            } label: {
                                Text("Войти")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(.cpText)
                                    .padding(.horizontal, 18)
                                    .frame(height: 44)
                                    .background(Color.cpGlassHi, in: RoundedRectangle(cornerRadius: 14))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(18)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.cpRim, lineWidth: 1))
                }
            }
            .padding(18)
            .padding(.bottom, 100)
        }
        .background(Color.clear)
        .onAppear { store.connectJamIfNeeded() }
    }
}

struct SettingsSheet: View {
    @EnvironmentObject var store: CpotifyStore
    @Environment(\.dismiss) var dismiss
    @Environment(\.openURL) var openURL

    var body: some View {
        ZStack {
            AmbientBackdrop(artURL: store.currentTrack?.art)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Image(systemName: "gearshape.fill")
                            .font(.title3)
                            .foregroundColor(.cpAccent)
                        Text("Настройки Cpotify")
                            .font(.headline.bold())
                            .foregroundColor(.cpText)
                        Spacer()
                        Button { dismiss() } label: {
                            Image(systemName: "xmark")
                                .foregroundColor(.cpText)
                                .frame(width: 34, height: 34)
                                .background(Color.cpGlass, in: Circle())
                        }
                        .buttonStyle(.plain)
                    }

                    // Self-hosted iOS Update Card
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Обновления iOS")
                                .font(.subheadline.bold())
                                .foregroundColor(.cpText)
                            Spacer()
                            Text("v\(store.appVersion)")
                                .font(.caption)
                                .foregroundColor(.cpMuted)
                        }
                        if store.iosUpdateAvailable, !store.iosUpdateURL.isEmpty {
                            Text("Доступна версия \(store.iosLatestVersion)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.cpAccent)
                            ForEach(store.iosUpdateNotes, id: \.self) { note in
                                Text("· \(note)")
                                    .font(.caption)
                                    .foregroundColor(.cpMuted)
                            }
                            HStack(spacing: 10) {
                                #if os(iOS)
                                Button {
                                    let enc = store.iosUpdateURL.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? store.iosUpdateURL
                                    if let u = URL(string: "apple-magnifier://install?url=\(enc)") {
                                        openURL(u)
                                    }
                                } label: {
                                    Text("TrollStore")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(Color(red: 0.16, green: 0.06, blue: 0.0))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(Color.cpAccent, in: Capsule())
                                }
                                .buttonStyle(.plain)
                                #endif
                                Button {
                                    if let u = URL(string: store.iosUpdateURL) { openURL(u) }
                                } label: {
                                    Text("Скачать .ipa")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(.cpText)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(Color.cpGlassHi, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        } else {
                            HStack {
                                Text(store.iosUpdateChecking ? "Проверка..." : "Установлена актуальная версия")
                                    .font(.caption)
                                    .foregroundColor(.cpMuted)
                                Spacer()
                                Button { store.checkIOSUpdates() } label: {
                                    Text("Проверить")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(.cpAccent)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(16)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.cpRim, lineWidth: 1))

                    // Discord Rich Presence Card (Official Social SDK OAuth2 PKCE)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Discord Rich Presence")
                                .font(.subheadline.bold())
                                .foregroundColor(.cpText)
                            Spacer()
                            if store.discordConnected {
                                HStack(spacing: 5) {
                                    Circle().fill(Color.green).frame(width: 7, height: 7)
                                    Text(store.discordUsername.isEmpty ? "Подключен" : store.discordUsername)
                                        .font(.caption.weight(.medium))
                                        .foregroundColor(.cpText)
                                }
                            }
                        }

                        if store.discordConnected {
                            Toggle("Показывать трек в статусе Discord", isOn: Binding(
                                get: { store.discordRpcEnabled },
                                set: { store.setDiscordRpcEnabled($0) }
                            ))
                            .tint(.cpAccent)
                            .foregroundColor(.cpText)

                            HStack(spacing: 10) {
                                Button { store.updateDiscordRPC(force: true) } label: {
                                    Text("Обновить статус")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(.cpText)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(Color.cpGlassHi, in: Capsule())
                                }
                                .buttonStyle(.plain)

                                Button { store.disconnectDiscord() } label: {
                                    Text("Отключить")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(.red.opacity(0.9))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(Color.red.opacity(0.14), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        } else {
                            Text("Подвяжи Discord через официальную авторизацию, чтобы статус \"Слушает Cpotify\" работал прямо с телефона без ПК.")
                                .font(.caption)
                                .foregroundColor(.cpMuted)
                            Button { store.startDiscordAuth() } label: {
                                HStack(spacing: 8) {
                                    if store.discordAuthLoading {
                                        ProgressView().tint(Color(red: 0.16, green: 0.06, blue: 0.0))
                                    }
                                    Text(store.discordAuthLoading ? "Ожидание Discord..." : "Подключить Discord")
                                        .font(.caption.weight(.semibold))
                                }
                                .foregroundColor(Color(red: 0.16, green: 0.06, blue: 0.0))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                                .background(Color.cpAccent, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }

                        if let err = store.discordError, !err.isEmpty {
                            Text(err)
                                .font(.caption)
                                .foregroundColor(.red.opacity(0.9))
                        }
                    }
                    .padding(16)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.cpRim, lineWidth: 1))

                    #if os(iOS)
                    // Lock Screen & Dynamic Island Tweak Settings
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Экран блокировки и Dynamic Island")
                            .font(.subheadline.bold())
                            .foregroundColor(.cpText)
                        Text("Управляет твиком Cpotify LockScreen & Lyrics из репозитория (изменения применяются без респринга).")
                            .font(.caption)
                            .foregroundColor(.cpMuted)

                        Toggle("Обои из песни на локскрине (Canvas)", isOn: $store.enableCanvasWallpaper)
                            .tint(.cpAccent)
                            .foregroundColor(.cpText)
                            .onChange(of: store.enableCanvasWallpaper) { _, _ in store.saveTweakPreferences() }

                        Toggle("Видео-обои MP4 (без звука)", isOn: $store.enableVideoCanvas)
                            .tint(.cpAccent)
                            .foregroundColor(.cpText)
                            .onChange(of: store.enableVideoCanvas) { _, _ in store.saveTweakPreferences() }

                        Toggle("Текст песни над мини-плеером", isOn: $store.enableLockScreenLyrics)
                            .tint(.cpAccent)
                            .foregroundColor(.cpText)
                            .onChange(of: store.enableLockScreenLyrics) { _, _ in store.saveTweakPreferences() }

                        Toggle("Текст песни в Dynamic Island", isOn: $store.enableIslandLyrics)
                            .tint(.cpAccent)
                            .foregroundColor(.cpText)
                            .onChange(of: store.enableIslandLyrics) { _, _ in store.saveTweakPreferences() }

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Затемнение обоев")
                                    .font(.caption)
                                    .foregroundColor(.cpMuted)
                                Spacer()
                                Text("\(Int(store.wallpaperDim * 100))%")
                                    .font(.caption.monospacedDigit())
                                    .foregroundColor(.cpMuted)
                            }
                            Slider(value: $store.wallpaperDim, in: 0.1...0.75)
                                .tint(.cpAccent)
                                .onChange(of: store.wallpaperDim) { _, _ in store.saveTweakPreferences() }
                        }
                    }
                    .padding(16)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.cpRim, lineWidth: 1))

                    // Jailbreak APT Repo Card
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Репозиторий Sileo / Zebra")
                            .font(.subheadline.bold())
                            .foregroundColor(.cpText)
                        Text("https://cpotify.legitplayer.club/repo")
                            .font(.caption.monospaced())
                            .foregroundColor(.cpMuted)
                        HStack(spacing: 10) {
                            Button {
                                if let u = URL(string: "sileo://source/https://cpotify.legitplayer.club/repo") { openURL(u) }
                            } label: {
                                Text("Добавить в Sileo")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(Color(red: 0.16, green: 0.06, blue: 0.0))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(Color.cpAccent, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            Button {
                                if let u = URL(string: "zbra://sources/add/https://cpotify.legitplayer.club/repo") { openURL(u) }
                            } label: {
                                Text("Zebra")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.cpText)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(Color.cpGlassHi, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.cpRim, lineWidth: 1))
                    #endif
                }
                .padding(20)
            }
        }
        .onAppear { store.checkIOSUpdates() }
    }
}

struct YearRecapSheet: View {
    @EnvironmentObject var store: CpotifyStore
    @Environment(\.dismiss) var dismiss

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.18, green: 0.08, blue: 0.24), Color.cpBg, Color(red: 0.22, green: 0.10, blue: 0.05)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 16) {
                HStack {
                    CpotifyEmblem(size: 30)
                    Text("Итоги года Cpotify")
                        .font(.headline.bold())
                        .foregroundColor(.cpText)
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .foregroundColor(.cpText)
                            .frame(width: 34, height: 34)
                            .background(Color.cpGlass, in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)

                ScrollView {
                    VStack(spacing: 16) {
                        // Stat summary card
                        VStack(spacing: 10) {
                            Text("Твой год в музыке")
                                .font(.title2.bold())
                                .foregroundColor(.cpText)
                            HStack(spacing: 16) {
                                StatPill(value: "\(store.totalListenedMinutes)", label: "минут")
                                StatPill(value: "\(store.likedTracks.count)", label: "любимых")
                                StatPill(value: "\(store.playlists.count)", label: "плейлистов")
                            }
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.cpRim, lineWidth: 1))

                        // Top tracks
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Топ треков")
                                .font(.title3.bold())
                                .foregroundColor(.cpText)
                            ForEach(Array(store.topRecapTracks.enumerated()), id: \.element.uri) { idx, tr in
                                HStack(spacing: 12) {
                                    Text("#\(idx + 1)")
                                        .font(.headline.bold())
                                        .foregroundColor(.cpAccent)
                                        .frame(width: 28)
                                    CoverImage(url: tr.art, size: 46, radius: 10)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(tr.title).font(.subheadline.weight(.semibold)).foregroundColor(.cpText).lineLimit(1)
                                        Text(tr.artist).font(.caption).foregroundColor(.cpMuted).lineLimit(1)
                                    }
                                    Spacer()
                                    Button {
                                        store.play(track: tr, in: store.topRecapTracks)
                                        dismiss()
                                    } label: {
                                        Image(systemName: "play.circle.fill")
                                            .font(.title2)
                                            .foregroundColor(.cpAccent)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(18)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.cpRim, lineWidth: 1))

                        // Top artists
                        if !store.topRecapArtists.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Топ исполнителей")
                                    .font(.title3.bold())
                                    .foregroundColor(.cpText)
                                ForEach(Array(store.topRecapArtists.enumerated()), id: \.offset) { idx, pair in
                                    HStack {
                                        Text("\(idx + 1). \(pair.name)")
                                            .font(.body.weight(.medium))
                                            .foregroundColor(.cpText)
                                        Spacer()
                                        Text("\(pair.count) тр.")
                                            .font(.caption)
                                            .foregroundColor(.cpMuted)
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
                            .padding(18)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.cpRim, lineWidth: 1))
                        }
                    }
                    .padding(18)
                }
            }
        }
    }
}

struct StatPill: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 4) {
            Text(value).font(.title2.bold()).foregroundColor(.cpAccent)
            Text(label).font(.caption).foregroundColor(.cpMuted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.cpGlass, in: RoundedRectangle(cornerRadius: 14))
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
                                Text(pl.title).font(.body.weight(.semibold)).foregroundColor(.cpText).lineLimit(1)
                                Text(pl.owner.isEmpty ? "Spotify" : pl.owner).font(.caption).foregroundColor(.cpMuted).lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundColor(.cpMuted)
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
                            Text(title.isEmpty ? playlist.title : title).font(.title2.bold()).foregroundColor(.cpText)
                            Text(owner.isEmpty ? playlist.owner : owner).font(.subheadline).foregroundColor(.cpMuted)
                            HStack(spacing: 10) {
                                Button {
                                    if let first = tracks.first { store.play(track: first, in: tracks) }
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
                                    if let first = shuf.first { store.play(track: first, in: shuf) }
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
                            ForEach(tracks) { tr in TrackRow(track: tr, list: tracks) }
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
    var isLiked: Bool { store.likedUris.contains(track.uri) }

    var body: some View {
        HStack(spacing: 12) {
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
                }
            }
            .buttonStyle(.plain)

            Button {
                store.toggleLike(track)
            } label: {
                Image(systemName: isLiked ? "heart.fill" : "heart")
                    .font(.subheadline)
                    .foregroundColor(isLiked ? .pink : .cpMuted)
                    .padding(6)
            }
            .buttonStyle(.plain)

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
}

struct MiniPlayerBar: View {
    @EnvironmentObject var store: CpotifyStore

    var body: some View {
        if let tr = store.currentTrack {
            HStack(spacing: 12) {
                CoverImage(url: tr.art, size: 42, radius: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr.title).font(.subheadline.weight(.semibold)).foregroundColor(.cpText).lineLimit(1)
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
    @State private var mode = 0 // 0 = Cover, 1 = Lyrics, 2 = Queue

    var body: some View {
        ZStack {
            AmbientBackdrop(artURL: store.currentTrack?.art)

            VStack(spacing: 16) {
                HStack {
                    Button { store.showNowPlaying = false } label: {
                        Image(systemName: "chevron.down")
                            .font(.headline)
                            .foregroundColor(.cpText)
                            .frame(width: 38, height: 38)
                            .background(Color.cpGlass, in: Circle())
                            .overlay(Circle().stroke(Color.cpRim, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Text(mode == 1 ? "Караоке" : (mode == 2 ? "Очередь" : "Сейчас играет"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.cpMuted)
                    Spacer()
                    HStack(spacing: 8) {
                        Button {
                            store.showDevices = true
                        } label: {
                            Image(systemName: "hifispeaker.2.fill")
                                .foregroundColor(store.connectDevices.count > 1 ? .cpAccent : .cpText)
                                .frame(width: 36, height: 36)
                                .background(Color.cpGlass, in: Circle())
                        }
                        .buttonStyle(.plain)
                        Button {
                            withAnimation { mode = (mode == 1 ? 0 : 1) }
                        } label: {
                            Image(systemName: "quote.bubble.fill")
                                .foregroundColor(mode == 1 ? .cpAccent : .cpText)
                                .frame(width: 36, height: 36)
                                .background(mode == 1 ? Color.cpAccent.opacity(0.2) : Color.cpGlass, in: Circle())
                        }
                        .buttonStyle(.plain)
                        Button {
                            withAnimation { mode = (mode == 2 ? 0 : 2) }
                        } label: {
                            Image(systemName: "list.bullet")
                                .foregroundColor(mode == 2 ? .cpAccent : .cpText)
                                .frame(width: 36, height: 36)
                                .background(mode == 2 ? Color.cpAccent.opacity(0.2) : Color.cpGlass, in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let tr = store.currentTrack {
                    if mode == 1 {
                        ScrollViewReader { proxy in
                            ScrollView(showsIndicators: false) {
                                VStack(alignment: .leading, spacing: 16) {
                                    if !store.syncedLyrics.isEmpty {
                                        ForEach(store.syncedLyrics) { line in
                                            let active = isLineActive(line)
                                            Text(line.text)
                                                .font(active ? .title2.bold() : .title3.weight(.medium))
                                                .foregroundColor(active ? .white : .white.opacity(0.36))
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .id(line.id)
                                                .onTapGesture { store.seek(to: line.time) }
                                        }
                                    } else if !store.plainLyrics.isEmpty {
                                        Text(store.plainLyrics).font(.title3).foregroundColor(.cpText.opacity(0.9))
                                    } else {
                                        Text("Текст песни не найден").foregroundColor(.cpMuted)
                                            .frame(maxWidth: .infinity, minHeight: 220)
                                    }
                                }
                                .padding(.vertical, 20)
                            }
                            .onChange(of: activeLineId) { newId in
                                if let newId {
                                    withAnimation(.easeInOut(duration: 0.35)) {
                                        proxy.scrollTo(newId, anchor: .center)
                                    }
                                }
                            }
                        }
                        .frame(maxHeight: 340)
                    } else if mode == 2 {
                        ScrollView {
                            LazyVStack(spacing: 8) {
                                ForEach(store.queue) { qtr in
                                    TrackRow(track: qtr, list: store.queue)
                                }
                            }
                        }
                        .frame(maxHeight: 340)
                    } else {
                        CoverImage(url: tr.art, size: 270, radius: 24)
                            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.cpRim, lineWidth: 1))
                            .shadow(color: .black.opacity(0.55), radius: 28, y: 14)
                            .padding(.top, 8)
                    }

                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tr.title).font(.title2.bold()).foregroundColor(.cpText).lineLimit(1)
                            Text(tr.artist).font(.body).foregroundColor(.cpMuted).lineLimit(1)
                        }
                        Spacer()
                        Button { store.toggleLike(tr) } label: {
                            Image(systemName: store.likedUris.contains(tr.uri) ? "heart.fill" : "heart")
                                .font(.title2)
                                .foregroundColor(store.likedUris.contains(tr.uri) ? .pink : .cpMuted)
                        }
                        .buttonStyle(.plain)
                    }

                    VStack(spacing: 6) {
                        Slider(
                            value: Binding(get: { store.currentTime }, set: { store.seek(to: $0) }),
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

                    HStack(spacing: 28) {
                        Button { store.shuffleEnabled.toggle() } label: {
                            Image(systemName: "shuffle")
                                .font(.body)
                                .foregroundColor(store.shuffleEnabled ? .cpAccent : .cpMuted)
                        }
                        .buttonStyle(.plain)

                        Button { store.playPrev() } label: {
                            Image(systemName: "backward.fill").font(.title2).foregroundColor(.cpText)
                        }
                        .buttonStyle(.plain)

                        Button { store.togglePlayPause() } label: {
                            ZStack {
                                Circle()
                                    .fill(Color.cpGlassHi)
                                    .frame(width: 70, height: 70)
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
                            Image(systemName: "forward.fill").font(.title2).foregroundColor(.cpText)
                        }
                        .buttonStyle(.plain)

                        Button { store.repeatMode = store.repeatMode.next } label: {
                            Image(systemName: store.repeatMode == .one ? "repeat.1" : "repeat")
                                .font(.body)
                                .foregroundColor(store.repeatMode == .off ? .cpMuted : .cpAccent)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 4)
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

struct DevicesSheet: View {
    @EnvironmentObject var store: CpotifyStore
    @Environment(\.dismiss) var dismiss

    var body: some View {
        ZStack {
            AmbientBackdrop(artURL: store.currentTrack?.art)
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Image(systemName: "hifispeaker.2.fill")
                        .font(.title3)
                        .foregroundColor(.cpAccent)
                    Text("Устройства Cpotify Connect")
                        .font(.headline.bold())
                        .foregroundColor(.cpText)
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .foregroundColor(.cpText)
                            .frame(width: 34, height: 34)
                            .background(Color.cpGlass, in: Circle())
                    }
                    .buttonStyle(.plain)
                }

                if store.connectDevices.isEmpty {
                    Text("Нет подключенных устройств. Открой Cpotify на ПК или Mac под тем же аккаунтом.")
                        .font(.subheadline)
                        .foregroundColor(.cpMuted)
                        .padding(.top, 20)
                } else {
                    ScrollView {
                        VStack(spacing: 12) {
                            ForEach(store.connectDevices) { dev in
                                let isMe = dev.device_id == store.localDeviceId
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(spacing: 12) {
                                        Image(systemName: dev.device_type == "mobile" ? "iphone" : "desktopcomputer")
                                            .font(.title2)
                                            .foregroundColor(isMe ? .cpAccent : .cpText)
                                            .frame(width: 36)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(isMe ? "\(dev.name) (это устройство)" : dev.name)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundColor(.cpText)
                                            if let tr = dev.track {
                                                Text("\(tr.title) · \(tr.artist)")
                                                    .font(.caption)
                                                    .foregroundColor(.cpMuted)
                                                    .lineLimit(1)
                                            } else {
                                                Text(dev.is_playing ? "Воспроизведение" : "Онлайн")
                                                    .font(.caption)
                                                    .foregroundColor(.cpMuted)
                                            }
                                        }
                                        Spacer()
                                        Button {
                                            store.transferPlayback(to: dev)
                                        } label: {
                                            Text(isMe ? "Забрать сюда" : "Передать")
                                                .font(.caption.weight(.semibold))
                                                .foregroundColor(Color(red: 0.16, green: 0.06, blue: 0.0))
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 7)
                                                .background(Color.cpAccent, in: Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }

                                    if !isMe {
                                        HStack(spacing: 18) {
                                            Spacer()
                                            Button { store.sendRemote("prev", to: dev) } label: {
                                                Image(systemName: "backward.fill").foregroundColor(.cpText)
                                            }.buttonStyle(.plain)
                                            Button { store.sendRemote("toggle", to: dev) } label: {
                                                Image(systemName: dev.is_playing ? "pause.fill" : "play.fill")
                                                    .foregroundColor(.cpAccent)
                                            }.buttonStyle(.plain)
                                            Button { store.sendRemote("next", to: dev) } label: {
                                                Image(systemName: "forward.fill").foregroundColor(.cpText)
                                            }.buttonStyle(.plain)
                                            Spacer()
                                        }
                                        .padding(.top, 4)
                                    }
                                }
                                .padding(14)
                                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .stroke(isMe ? Color.cpAccent.opacity(0.5) : Color.cpRim, lineWidth: 1)
                                )
                            }
                        }
                    }
                }
                Spacer()
            }
            .padding(20)
        }
        .onAppear { store.connectJamIfNeeded() }
    }
}

struct SettingsSheet: View {
    @EnvironmentObject var store: CpotifyStore
    @Environment(\.dismiss) var dismiss
    @Environment(\.openURL) var openURL

    var body: some View {
        ZStack {
            AmbientBackdrop(artURL: store.currentTrack?.art)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Image(systemName: "gearshape.fill")
                            .font(.title3)
                            .foregroundColor(.cpAccent)
                        Text("Настройки Cpotify")
                            .font(.headline.bold())
                            .foregroundColor(.cpText)
                        Spacer()
                        Button { dismiss() } label: {
                            Image(systemName: "xmark")
                                .foregroundColor(.cpText)
                                .frame(width: 34, height: 34)
                                .background(Color.cpGlass, in: Circle())
                        }
                        .buttonStyle(.plain)
                    }

                    // Self-hosted iOS Update Card
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Обновления iOS")
                                .font(.subheadline.bold())
                                .foregroundColor(.cpText)
                            Spacer()
                            Text("v\(store.appVersion)")
                                .font(.caption)
                                .foregroundColor(.cpMuted)
                        }
                        if store.iosUpdateAvailable, !store.iosUpdateURL.isEmpty {
                            Text("Доступна версия \(store.iosLatestVersion)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.cpAccent)
                            ForEach(store.iosUpdateNotes, id: \.self) { note in
                                Text("· \(note)")
                                    .font(.caption)
                                    .foregroundColor(.cpMuted)
                            }
                            HStack(spacing: 10) {
                                #if os(iOS)
                                Button {
                                    let enc = store.iosUpdateURL.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? store.iosUpdateURL
                                    if let u = URL(string: "apple-magnifier://install?url=\(enc)") {
                                        openURL(u)
                                    }
                                } label: {
                                    Text("TrollStore")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(Color(red: 0.16, green: 0.06, blue: 0.0))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(Color.cpAccent, in: Capsule())
                                }
                                .buttonStyle(.plain)
                                #endif
                                Button {
                                    if let u = URL(string: store.iosUpdateURL) { openURL(u) }
                                } label: {
                                    Text("Скачать .ipa")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(.cpText)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(Color.cpGlassHi, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        } else {
                            HStack {
                                Text(store.iosUpdateChecking ? "Проверка..." : "Установлена актуальная версия")
                                    .font(.caption)
                                    .foregroundColor(.cpMuted)
                                Spacer()
                                Button { store.checkIOSUpdates() } label: {
                                    Text("Проверить")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(.cpAccent)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(16)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.cpRim, lineWidth: 1))

                    // Discord Rich Presence Card (Official Social SDK OAuth2 PKCE)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Discord Rich Presence")
                                .font(.subheadline.bold())
                                .foregroundColor(.cpText)
                            Spacer()
                            if store.discordConnected {
                                HStack(spacing: 5) {
                                    Circle().fill(Color.green).frame(width: 7, height: 7)
                                    Text(store.discordUsername.isEmpty ? "Подключен" : store.discordUsername)
                                        .font(.caption.weight(.medium))
                                        .foregroundColor(.cpText)
                                }
                            }
                        }

                        if store.discordConnected {
                            Toggle("Показывать трек в статусе Discord", isOn: Binding(
                                get: { store.discordRpcEnabled },
                                set: { store.setDiscordRpcEnabled($0) }
                            ))
                            .tint(.cpAccent)
                            .foregroundColor(.cpText)

                            HStack(spacing: 10) {
                                Button { store.updateDiscordRPC(force: true) } label: {
                                    Text("Обновить статус")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(.cpText)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(Color.cpGlassHi, in: Capsule())
                                }
                                .buttonStyle(.plain)

                                Button { store.disconnectDiscord() } label: {
                                    Text("Отключить")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(.red.opacity(0.9))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(Color.red.opacity(0.14), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        } else {
                            Text("Подвяжи Discord через официальную авторизацию, чтобы статус \"Слушает Cpotify\" работал прямо с телефона без ПК.")
                                .font(.caption)
                                .foregroundColor(.cpMuted)
                            Button { store.startDiscordAuth() } label: {
                                HStack(spacing: 8) {
                                    if store.discordAuthLoading {
                                        ProgressView().tint(Color(red: 0.16, green: 0.06, blue: 0.0))
                                    }
                                    Text(store.discordAuthLoading ? "Ожидание Discord..." : "Подключить Discord")
                                        .font(.caption.weight(.semibold))
                                }
                                .foregroundColor(Color(red: 0.16, green: 0.06, blue: 0.0))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                                .background(Color.cpAccent, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }

                        if let err = store.discordError, !err.isEmpty {
                            Text(err)
                                .font(.caption)
                                .foregroundColor(.red.opacity(0.9))
                        }
                    }
                    .padding(16)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.cpRim, lineWidth: 1))

                    #if os(iOS)
                    // Lock Screen & Dynamic Island Tweak Settings
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Экран блокировки и Dynamic Island")
                            .font(.subheadline.bold())
                            .foregroundColor(.cpText)
                        Text("Управляет твиком Cpotify LockScreen & Lyrics из репозитория (изменения применяются без респринга).")
                            .font(.caption)
                            .foregroundColor(.cpMuted)

                        Toggle("Обои из песни на локскрине (Canvas)", isOn: $store.enableCanvasWallpaper)
                            .tint(.cpAccent)
                            .foregroundColor(.cpText)
                            .onChange(of: store.enableCanvasWallpaper) { _, _ in store.saveTweakPreferences() }

                        Toggle("Видео-обои MP4 (без звука)", isOn: $store.enableVideoCanvas)
                            .tint(.cpAccent)
                            .foregroundColor(.cpText)
                            .onChange(of: store.enableVideoCanvas) { _, _ in store.saveTweakPreferences() }

                        Toggle("Текст песни над мини-плеером", isOn: $store.enableLockScreenLyrics)
                            .tint(.cpAccent)
                            .foregroundColor(.cpText)
                            .onChange(of: store.enableLockScreenLyrics) { _, _ in store.saveTweakPreferences() }

                        Toggle("Текст песни в Dynamic Island", isOn: $store.enableIslandLyrics)
                            .tint(.cpAccent)
                            .foregroundColor(.cpText)
                            .onChange(of: store.enableIslandLyrics) { _, _ in store.saveTweakPreferences() }

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Затемнение обоев")
                                    .font(.caption)
                                    .foregroundColor(.cpMuted)
                                Spacer()
                                Text("\(Int(store.wallpaperDim * 100))%")
                                    .font(.caption.monospacedDigit())
                                    .foregroundColor(.cpMuted)
                            }
                            Slider(value: $store.wallpaperDim, in: 0.1...0.75)
                                .tint(.cpAccent)
                                .onChange(of: store.wallpaperDim) { _, _ in store.saveTweakPreferences() }
                        }
                    }
                    .padding(16)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.cpRim, lineWidth: 1))

                    // Jailbreak APT Repo Card
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Репозиторий Sileo / Zebra")
                            .font(.subheadline.bold())
                            .foregroundColor(.cpText)
                        Text("https://cpotify.legitplayer.club/repo")
                            .font(.caption.monospaced())
                            .foregroundColor(.cpMuted)
                        HStack(spacing: 10) {
                            Button {
                                if let u = URL(string: "sileo://source/https://cpotify.legitplayer.club/repo") { openURL(u) }
                            } label: {
                                Text("Добавить в Sileo")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(Color(red: 0.16, green: 0.06, blue: 0.0))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(Color.cpAccent, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            Button {
                                if let u = URL(string: "zbra://sources/add/https://cpotify.legitplayer.club/repo") { openURL(u) }
                            } label: {
                                Text("Zebra")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.cpText)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(Color.cpGlassHi, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.cpRim, lineWidth: 1))
                    #endif
                }
                .padding(20)
            }
        }
        .onAppear { store.checkIOSUpdates() }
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
