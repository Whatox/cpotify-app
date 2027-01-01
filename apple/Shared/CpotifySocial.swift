import SwiftUI
import CryptoKit
#if os(iOS)
import PhotosUI
#elseif os(macOS)
import AppKit
import UniformTypeIdentifiers
#endif

struct SocialFriendItem: Identifiable, Hashable {
    let id: String
    let username: String
    let avatarURL: String
    let isOnline: Bool
    let isPlaying: Bool
    let trackTitle: String
    let trackArtist: String
    let hasCpotify: Bool
    let joinedText: String
}

struct SocialChatMsg: Identifiable, Hashable {
    let id: String
    let sender: String
    let own: Bool
    let text: String
    let imageURL: String?
    let sharedTrack: SharedTrackCard?
    let timestamp: TimeInterval
}

struct SharedTrackCard: Hashable, Codable {
    let id: String
    let title: String
    let artist: String
    let art: String
    let uri: String
}

struct LeaderboardFriendRow: Identifiable, Hashable {
    let id: String
    let rank: Int
    let username: String
    let avatarURL: String
    let minutes: Int
    let plays: Int
}

@MainActor
final class CpotifySocialManager: ObservableObject {
    static let shared = CpotifySocialManager()
    static let baseURL = "https://cpotify.legitplayer.club"

    @Published var friends: [SocialFriendItem] = []
    @Published var leaderboard: [LeaderboardFriendRow] = []
    @Published var selectedFriendId: String? = nil
    @Published var messages: [SocialChatMsg] = []
    @Published var chatDraft: String = ""
    @Published var chatStatus: String = ""
    @Published var loadingFriends = false
    @Published var uploadingPhoto = false
    @Published var miniProfileFriend: SocialFriendItem? = nil

    @Published var pinnedIds: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "cp_pinned_friends") ?? [])
    @Published var blockedIds: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "cp_blocked_friends") ?? [])
    @Published var notes: [String: String] = (UserDefaults.standard.dictionary(forKey: "cp_friend_notes") as? [String: String]) ?? [:]
    @Published var nicknames: [String: String] = (UserDefaults.standard.dictionary(forKey: "cp_friend_nicks") as? [String: String]) ?? [:]
    @Published var streaks: [String: Int] = (UserDefaults.standard.dictionary(forKey: "cp_friend_streaks") as? [String: Int]) ?? [:]

    private var pollTask: Task<Void, Never>? = nil

    func displayName(for friend: SocialFriendItem) -> String {
        if let nick = nicknames[friend.id]?.trimmingCharacters(in: .whitespacesAndNewlines), !nick.isEmpty {
            return nick
        }
        return friend.username
    }

    func togglePin(_ id: String) {
        if pinnedIds.contains(id) { pinnedIds.remove(id) } else { pinnedIds.insert(id) }
        UserDefaults.standard.set(Array(pinnedIds), forKey: "cp_pinned_friends")
    }

    func toggleBlock(_ id: String) {
        if blockedIds.contains(id) { blockedIds.remove(id) } else { blockedIds.insert(id); pinnedIds.remove(id) }
        UserDefaults.standard.set(Array(blockedIds), forKey: "cp_blocked_friends")
        UserDefaults.standard.set(Array(pinnedIds), forKey: "cp_pinned_friends")
    }

    func setNote(_ id: String, value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { notes.removeValue(forKey: id) } else { notes[id] = trimmed }
        UserDefaults.standard.set(notes, forKey: "cp_friend_notes")
    }

    func setNickname(_ id: String, value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { nicknames.removeValue(forKey: id) } else { nicknames[id] = trimmed }
        UserDefaults.standard.set(nicknames, forKey: "cp_friend_nicks")
    }

    func visibleFriends() -> [SocialFriendItem] {
        friends
            .filter { !blockedIds.contains($0.id) }
            .sorted { a, b in
                let ap = pinnedIds.contains(a.id)
                let bp = pinnedIds.contains(b.id)
                if ap != bp { return ap }
                if a.isOnline != b.isOnline { return a.isOnline }
                return displayName(for: a).localizedCaseInsensitiveCompare(displayName(for: b)) == .orderedAscending
            }
    }

    func refreshFriends(myName: String) {
        loadingFriends = true
        Task.detached {
            var loaded: [SocialFriendItem] = []
            var board: [LeaderboardFriendRow] = []
            if let url = URL(string: "\(Self.baseURL)/api/v1/leaderboard?period=all_time"),
               let (data, _) = try? await URLSession.shared.data(from: url),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let entries = json["entries"] as? [[String: Any]] {
                for (idx, e) in entries.enumerated() {
                    let uid = String(describing: e["sc_user_id"] ?? idx)
                    let uname = (e["username"] as? String) ?? "User"
                    let av = (e["avatar_url"] as? String) ?? ""
                    let mins = (e["total_minutes"] as? Int) ?? 0
                    let plays = (e["plays"] as? Int) ?? 0
                    board.append(LeaderboardFriendRow(
                        id: uid, rank: idx + 1, username: uname, avatarURL: av, minutes: mins, plays: plays
                    ))
                    if uname.lowercased() != myName.lowercased() {
                        loaded.append(SocialFriendItem(
                            id: uid,
                            username: uname,
                            avatarURL: av,
                            isOnline: false,
                            isPlaying: false,
                            trackTitle: "",
                            trackArtist: "",
                            hasCpotify: true,
                            joinedText: "2026–2027"
                        ))
                    }
                }
            }
            await MainActor.run {
                self.friends = loaded
                self.leaderboard = board
                self.loadingFriends = false
                if self.selectedFriendId == nil, let first = self.visibleFriends().first {
                    self.selectedFriendId = first.id
                }
            }
        }
    }

    private func chatRoomId(myId: String, peerId: String) -> String {
        let pair = [myId.lowercased(), peerId.lowercased()].sorted().joined(separator: ":")
        let digest = SHA256.hash(data: Data("cpotify-dm-v1:\(pair)".utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    func openChat(myId: String, peerId: String) {
        selectedFriendId = peerId
        messages = []
        chatStatus = ""
        pollTask?.cancel()
        let room = chatRoomId(myId: myId, peerId: peerId)
        pollTask = Task {
            while !Task.isCancelled {
                await fetchRoomMessages(room: room, myId: myId)
                try? await Task.sleep(nanoseconds: 2_500_000_000)
            }
        }
    }

    func stopChatPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    private func fetchRoomMessages(room: String, myId: String) async {
        guard let url = URL(string: "\(Self.baseURL)/api/chat/\(room)") else { return }
        guard let (data, resp) = try? await URLSession.shared.data(from: url),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return }
        var parsed: [SocialChatMsg] = []
        for item in arr {
            guard let iv = item["iv"] as? String,
                  let hexData = item["data"] as? String,
                  let raw = Data(hexString: hexData),
                  let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] else { continue }
            let sender = (obj["from"] as? String) ?? ""
            let text = (obj["text"] as? String) ?? ""
            let ts = (obj["ts"] as? TimeInterval) ?? 0
            let imgUrl = text.hasPrefix("CPOTIFY_IMG::") ? String(text.dropFirst("CPOTIFY_IMG::".count)) : nil
            var trackCard: SharedTrackCard? = nil
            if text.hasPrefix("CPOTIFY_TRACK::"),
               let jsonData = String(text.dropFirst("CPOTIFY_TRACK::".count)).data(using: .utf8) {
                trackCard = try? JSONDecoder().decode(SharedTrackCard.self, from: jsonData)
            }
            parsed.append(SocialChatMsg(
                id: iv,
                sender: sender,
                own: sender.lowercased() == myId.lowercased(),
                text: (imgUrl == nil && trackCard == nil) ? text : "",
                imageURL: imgUrl,
                sharedTrack: trackCard,
                timestamp: ts
            ))
        }
        await MainActor.run {
            self.messages = parsed
        }
    }

    func sendText(myId: String, peerId: String, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let room = chatRoomId(myId: myId, peerId: peerId)
        let payload: [String: Any] = ["from": myId, "text": trimmed, "ts": Date().timeIntervalSince1970]
        guard let raw = try? JSONSerialization.data(withJSONObject: payload) else { return }
        let ivBytes = (0..<12).map { _ in UInt8.random(in: 0...255) }
        let ivHex = ivBytes.map { String(format: "%02x", $0) }.joined()
        let dataHex = raw.map { String(format: "%02x", $0) }.joined()
        Task.detached {
            guard let url = URL(string: "\(Self.baseURL)/api/chat/\(room)") else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["iv": ivHex, "data": dataHex])
            _ = try? await URLSession.shared.data(for: req)
            await self.fetchRoomMessages(room: room, myId: myId)
        }
    }

    func sendTrack(myId: String, peerId: String, track: TrackItem) {
        let card = SharedTrackCard(id: track.id, title: track.title, artist: track.artist, art: track.art, uri: track.uri)
        if let encoded = try? JSONEncoder().encode(card), let str = String(data: encoded, encoding: .utf8) {
            sendText(myId: myId, peerId: peerId, text: "CPOTIFY_TRACK::\(str)")
        }
    }

    func sendImageData(myId: String, peerId: String, data: Data) {
        guard data.count <= 4_000_000 else {
            chatStatus = "Файл больше 4 МБ"
            return
        }
        uploadingPhoto = true
        chatStatus = "Загружаем фото…"
        let b64 = data.base64EncodedString()
        Task.detached {
            guard let url = URL(string: "\(Self.baseURL)/api/v2/social/chat-media") else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["image": b64])
            if let (respData, resp) = try? await URLSession.shared.data(for: req),
               let code = (resp as? HTTPURLResponse)?.statusCode, (200...299).contains(code),
               let obj = try? JSONSerialization.jsonObject(with: respData) as? [String: Any],
               let path = obj["url"] as? String {
                let fullUrl = "\(Self.baseURL)\(path)"
                await MainActor.run {
                    self.uploadingPhoto = false
                    self.chatStatus = ""
                    self.sendText(myId: myId, peerId: peerId, text: "CPOTIFY_IMG::\(fullUrl)")
                }
            } else {
                await MainActor.run {
                    self.uploadingPhoto = false
                    self.chatStatus = "Не удалось загрузить фото"
                }
            }
        }
    }
}

private extension Data {
    init?(hexString: String) {
        let len = hexString.count / 2
        var data = Data(capacity: len)
        var idx = hexString.startIndex
        for _ in 0..<len {
            let next = hexString.index(idx, offsetBy: 2)
            guard let b = UInt8(hexString[idx..<next], radix: 16) else { return nil }
            data.append(b)
            idx = next
        }
        self = data
    }
}

struct FriendsTabView: View {
    @EnvironmentObject var store: CpotifyStore
    @ObservedObject private var social = CpotifySocialManager.shared
    @State private var subTab = 0 // 0 = Друзья, 1 = Топ
    @State private var hideFriendsList = false
    @State private var editTarget: (id: String, name: String, isNick: Bool)? = nil
    @State private var editDraft = ""
    #if os(iOS)
    @State private var pickedPhoto: PhotosPickerItem? = nil
    #endif

    private var myIdentity: String {
        store.user?.name ?? "me"
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Друзья")
                    .font(.title2.bold())
                    .foregroundColor(.cpText)
                Spacer()
                if subTab == 0 && hideFriendsList {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { hideFriendsList = false }
                    } label: {
                        Text("Показать друзей")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.cpText)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.cpGlassHi, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                HStack(spacing: 4) {
                    tabPill("Друзья", active: subTab == 0) { subTab = 0 }
                    tabPill("Топ", active: subTab == 1) { subTab = 1 }
                }
                .padding(3)
                .background(Color.cpGlass, in: Capsule())
                .overlay(Capsule().stroke(Color.cpRim, lineWidth: 0.8))

                Button {
                    social.refreshFriends(myName: myIdentity)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.subheadline)
                        .foregroundColor(.cpMuted)
                        .frame(width: 32, height: 32)
                        .background(Color.cpGlass, in: Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            if subTab == 1 {
                leaderboardView
            } else {
                #if os(macOS)
                HStack(spacing: 14) {
                    if !hideFriendsList {
                        friendsListPanel
                            .frame(width: 280)
                    }
                    chatPanel
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 104)
                #else
                if let fid = social.selectedFriendId,
                   let friend = social.visibleFriends().first(where: { $0.id == fid }),
                   hideFriendsList {
                    VStack(spacing: 8) {
                        chatPanelFor(friend)
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 96)
                } else {
                    friendsListPanel
                        .padding(.horizontal, 14)
                        .padding(.bottom, 96)
                }
                #endif
            }
        }
        .onAppear {
            if social.friends.isEmpty {
                social.refreshFriends(myName: myIdentity)
            }
        }
        .onDisappear {
            social.stopChatPolling()
        }
        .sheet(item: $social.miniProfileFriend) { friend in
            FriendMiniProfileSheet(friend: friend)
                .environmentObject(store)
        }
        .alert(editTarget?.isNick == true ? "Никнейм друга" : "Заметка о друге", isPresented: Binding(
            get: { editTarget != nil },
            set: { if !$0 { editTarget = nil } }
        )) {
            TextField(editTarget?.isNick == true ? "Никнейм" : "Заметка", text: $editDraft)
            Button("Отмена", role: .cancel) { editTarget = nil }
            Button("Сохранить") {
                if let t = editTarget {
                    if t.isNick { social.setNickname(t.id, value: editDraft) }
                    else { social.setNote(t.id, value: editDraft) }
                }
                editTarget = nil
            }
        }
    }

    private func tabPill(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundColor(active ? .black : .cpMuted)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(active ? Color.white : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var friendsListPanel: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Ваши друзья")
                    .font(.subheadline.bold())
                    .foregroundColor(.cpText)
                Spacer()
                #if os(macOS)
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { hideFriendsList = true }
                } label: {
                    Text("Скрыть")
                        .font(.caption)
                        .foregroundColor(.cpMuted)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.cpGlass, in: Capsule())
                }
                .buttonStyle(.plain)
                #endif
            }
            .padding(.horizontal, 6)

            ScrollView {
                LazyVStack(spacing: 6) {
                    let list = social.visibleFriends()
                    if social.loadingFriends && list.isEmpty {
                        ProgressView().tint(.cpAccent).padding(24)
                    } else if list.isEmpty {
                        Text("Друзей пока нет.")
                            .font(.caption)
                            .foregroundColor(.cpMuted)
                            .padding(24)
                    } else {
                        ForEach(list) { friend in
                            friendRow(friend)
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(Color.cpGlass, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.cpRim, lineWidth: 0.8))
    }

    private func friendRow(_ friend: SocialFriendItem) -> some View {
        let isSelected = social.selectedFriendId == friend.id
        let isPinned = social.pinnedIds.contains(friend.id)
        let streak = social.streaks[friend.id] ?? 0
        let name = social.displayName(for: friend)

        return Button {
            social.openChat(myId: myIdentity, peerId: friend.id)
            #if os(iOS)
            hideFriendsList = true
            #endif
        } label: {
            HStack(spacing: 10) {
                CoverImage(url: friend.avatarURL, size: 40, radius: 20)
                    .overlay(alignment: .bottomTrailing) {
                        if friend.isOnline {
                            Circle().fill(Color.green).frame(width: 10, height: 10)
                                .overlay(Circle().stroke(Color.cpBg, lineWidth: 2))
                        }
                    }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        if isPinned {
                            Text("★").font(.caption2).foregroundColor(.cpAccent)
                        }
                        Text(name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.cpText)
                            .lineLimit(1)
                        if friend.hasCpotify {
                            CpotifyEmblem(size: 14)
                        }
                    }
                    Text(friend.isPlaying && !friend.trackTitle.isEmpty
                         ? "♪ \(friend.trackTitle)"
                         : (friend.hasCpotify ? "В Cpotify" : "Нет в Cpotify"))
                        .font(.caption)
                        .foregroundColor(.cpMuted)
                        .lineLimit(1)
                }
                Spacer()
                if streak >= 3 {
                    Text("🔥 \(streak)")
                        .font(.caption2.bold())
                        .foregroundColor(.orange)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.orange.opacity(0.18), in: Capsule())
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(isSelected ? Color.cpGlassHi : Color.clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(isSelected ? Color.cpAccent.opacity(0.5) : Color.cpRim.opacity(0.4), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(isPinned ? "Открепить" : "Закрепить") { social.togglePin(friend.id) }
            Button("Профиль") { social.miniProfileFriend = friend }
            Button("Написать сообщение") {
                social.openChat(myId: myIdentity, peerId: friend.id)
                #if os(iOS)
                hideFriendsList = true
                #endif
            }
            Button("Добавить заметку") {
                editDraft = social.notes[friend.id] ?? ""
                editTarget = (friend.id, name, false)
            }
            Button("Добавить никнейм друга") {
                editDraft = social.nicknames[friend.id] ?? ""
                editTarget = (friend.id, name, true)
            }
            Divider()
            Button("Заблокировать", role: .destructive) { social.toggleBlock(friend.id) }
        }
    }

    @ViewBuilder
    private var chatPanel: some View {
        if let fid = social.selectedFriendId,
           let friend = social.visibleFriends().first(where: { $0.id == fid }) {
            chatPanelFor(friend)
        } else {
            VStack {
                Spacer()
                Text("Выберите друга слева")
                    .font(.subheadline)
                    .foregroundColor(.cpMuted)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.cpGlass, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.cpRim, lineWidth: 0.8))
        }
    }

    private func chatPanelFor(_ friend: SocialFriendItem) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button { social.miniProfileFriend = friend } label: {
                    HStack(spacing: 10) {
                        CoverImage(url: friend.avatarURL, size: 38, radius: 19)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Text(social.displayName(for: friend))
                                    .font(.headline)
                                    .foregroundColor(.cpText)
                                if friend.hasCpotify {
                                    CpotifyEmblem(size: 15)
                                }
                            }
                            Text(friend.hasCpotify ? "Пользователь Cpotify" : "Нет в Cpotify")
                                .font(.caption)
                                .foregroundColor(.cpMuted)
                        }
                    }
                }
                .buttonStyle(.plain)
                Spacer()
                if let s = social.streaks[friend.id], s >= 3 {
                    Text("🔥 \(s)")
                        .font(.caption.bold())
                        .foregroundColor(.orange)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.orange.opacity(0.18), in: Capsule())
                }
            }
            .padding(.bottom, 8)
            .overlay(alignment: .bottom) { Divider().background(Color.cpRim) }

            if !friend.hasCpotify {
                Spacer()
                VStack(spacing: 12) {
                    CpotifyEmblem(size: 42)
                    Text("У данного пользователя пока нету Cpotify, но вы всегда его можете пригласить.")
                        .font(.subheadline)
                        .foregroundColor(.cpText)
                        .multilineTextAlignment(.center)
                    Button {
                        copyToClipboard("https://cpotify.legitplayer.club")
                    } label: {
                        Text("Скопировать приглашение")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.black)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(Color.white, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(24)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        if social.messages.isEmpty {
                            Text("Напишите первое сообщение — за 3 дня общения появится огонёк 🔥")
                                .font(.caption)
                                .foregroundColor(.cpMuted)
                                .padding(.top, 40)
                        } else {
                            ForEach(social.messages) { msg in
                                HStack {
                                    if msg.own { Spacer(minLength: 48) }
                                    chatBubble(msg)
                                    if !msg.own { Spacer(minLength: 48) }
                                }
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }

                if !social.chatStatus.isEmpty {
                    Text(social.chatStatus)
                        .font(.caption)
                        .foregroundColor(.cpMuted)
                }

                HStack(spacing: 8) {
                    #if os(iOS)
                    PhotosPicker(selection: $pickedPhoto, matching: .images) {
                        Text("Фото")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.cpText)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(Color.cpGlassHi, in: Capsule())
                    }
                    .onChange(of: pickedPhoto) { _, newItem in
                        guard let item = newItem else { return }
                        Task {
                            if let data = try? await item.loadTransferable(type: Data.self) {
                                social.sendImageData(myId: myIdentity, peerId: friend.id, data: data)
                            }
                            pickedPhoto = nil
                        }
                    }
                    #else
                    Button {
                        let panel = NSOpenPanel()
                        panel.allowedContentTypes = [.png, .jpeg, .gif, .webP]
                        if panel.runModal() == .OK, let u = panel.url, let data = try? Data(contentsOf: u) {
                            social.sendImageData(myId: myIdentity, peerId: friend.id, data: data)
                        }
                    } label: {
                        Text("Фото")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.cpText)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(Color.cpGlassHi, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    #endif

                    TextField("Написать сообщение…", text: $social.chatDraft)
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.cpRim, lineWidth: 0.8))
                        .onSubmit {
                            let t = social.chatDraft
                            social.chatDraft = ""
                            social.sendText(myId: myIdentity, peerId: friend.id, text: t)
                        }

                    Button {
                        let t = social.chatDraft
                        social.chatDraft = ""
                        social.sendText(myId: myIdentity, peerId: friend.id, text: t)
                    } label: {
                        Text("Отправить")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.black)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(Color.white, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.cpGlass, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.cpRim, lineWidth: 0.8))
    }

    @ViewBuilder
    private func chatBubble(_ msg: SocialChatMsg) -> some View {
        if let imgStr = msg.imageURL, let u = URL(string: imgStr) {
            AsyncImage(url: u) { img in
                img.resizable().scaledToFit()
            } placeholder: {
                ProgressView().frame(width: 140, height: 100)
            }
            .frame(maxWidth: 240, maxHeight: 220)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        } else if let tr = msg.sharedTrack {
            Button {
                let item = TrackItem(uri: tr.uri, id: tr.id, title: tr.title, artist: tr.artist, album: "", art: tr.art, duration_ms: 0)
                store.play(track: item, in: [item])
            } label: {
                HStack(spacing: 10) {
                    CoverImage(url: tr.art, size: 42, radius: 9)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr.title).font(.caption.bold()).foregroundColor(.cpText).lineLimit(1)
                        Text(tr.artist).font(.caption2).foregroundColor(.cpMuted).lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    Image(systemName: "play.fill").font(.caption).foregroundColor(.cpAccent)
                }
                .padding(10)
                .frame(width: 240)
                .background(Color.cpGlassHi, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.cpAccent.opacity(0.45), lineWidth: 0.8))
            }
            .buttonStyle(.plain)
        } else {
            Text(msg.text)
                .font(.subheadline)
                .foregroundColor(msg.own ? .black : .cpText)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(msg.own ? Color.white : Color.cpGlassHi, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private var leaderboardView: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                ForEach(social.leaderboard) { row in
                    HStack(spacing: 12) {
                        Text("#\(row.rank)")
                            .font(.subheadline.bold())
                            .foregroundColor(row.rank == 1 ? .yellow : (row.rank == 2 ? .gray : .cpMuted))
                            .frame(width: 32, alignment: .leading)
                        CoverImage(url: row.avatarURL, size: 36, radius: 18)
                        Text(row.username)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.cpText)
                            .lineLimit(1)
                        Spacer()
                        Text("\(row.plays) просл.")
                            .font(.caption)
                            .foregroundColor(.cpMuted)
                        Text("\(row.minutes / 60)ч \(row.minutes % 60)м")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.cpText)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.cpGlass, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.cpRim, lineWidth: 0.8))
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 104)
        }
    }
}

struct FriendMiniProfileSheet: View {
    @EnvironmentObject var store: CpotifyStore
    @Environment(\.dismiss) var dismiss
    @ObservedObject private var social = CpotifySocialManager.shared
    let friend: SocialFriendItem

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [Color.cpAccent.opacity(0.6), Color.cpBg], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .frame(height: 110)
                CoverImage(url: friend.avatarURL, size: 74, radius: 37)
                    .padding(4)
                    .background(Color.cpBg, in: Circle())
                    .offset(x: 18, y: 34)
            }
            .padding(.bottom, 42)

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    Text(social.displayName(for: friend))
                        .font(.title2.bold())
                        .foregroundColor(.cpText)
                    if friend.hasCpotify {
                        CpotifyEmblem(size: 18)
                    }
                }

                if let note = social.notes[friend.id], !note.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Заметка").font(.caption.bold()).foregroundColor(.cpMuted)
                        Text(note).font(.subheadline).foregroundColor(.cpText)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("В числе участников с").font(.caption.bold()).foregroundColor(.cpMuted)
                    Text(friend.joinedText).font(.subheadline).foregroundColor(.cpText)
                }

                if !friend.trackTitle.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Последний трек").font(.caption.bold()).foregroundColor(.cpMuted)
                        HStack(spacing: 10) {
                            CpotifyEmblem(size: 32)
                            VStack(alignment: .leading) {
                                Text(friend.trackTitle).font(.subheadline.bold()).foregroundColor(.cpText)
                                Text(friend.trackArtist).font(.caption).foregroundColor(.cpMuted)
                            }
                            Spacer()
                        }
                        .padding(12)
                        .background(Color.cpGlassHi, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }

                Spacer()
                Button { dismiss() } label: {
                    Text("Закрыть")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(Color.white, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(20)
        }
        .background(Color.cpBg)
        .preferredColorScheme(.dark)
    }
}

struct ShareTrackToFriendSheet: View {
    @EnvironmentObject var store: CpotifyStore
    @Environment(\.dismiss) var dismiss
    @ObservedObject private var social = CpotifySocialManager.shared
    let track: TrackItem

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Отправить трек другу")
                    .font(.headline)
                    .foregroundColor(.cpText)
                Spacer()
                Button("Закрыть") { dismiss() }
                    .foregroundColor(.cpMuted)
            }

            HStack(spacing: 10) {
                CoverImage(url: track.art, size: 46, radius: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title).font(.subheadline.bold()).foregroundColor(.cpText).lineLimit(1)
                    Text(track.artist).font(.caption).foregroundColor(.cpMuted).lineLimit(1)
                }
                Spacer()
            }
            .padding(10)
            .background(Color.cpGlassHi, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(social.visibleFriends()) { friend in
                        Button {
                            social.sendTrack(myId: store.user?.name ?? "me", peerId: friend.id, track: track)
                            dismiss()
                        } label: {
                            HStack(spacing: 10) {
                                CoverImage(url: friend.avatarURL, size: 36, radius: 18)
                                Text(social.displayName(for: friend))
                                    .font(.subheadline.weight(.medium))
                                    .foregroundColor(.cpText)
                                Spacer()
                                Text("Отправить")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.black)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Color.white, in: Capsule())
                            }
                            .padding(10)
                            .background(Color.cpGlass, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(20)
        .background(Color.cpBg)
        .preferredColorScheme(.dark)
        .onAppear {
            if social.friends.isEmpty {
                social.refreshFriends(myName: store.user?.name ?? "me")
            }
        }
    }
}
