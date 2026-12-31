import SwiftUI
import PhotosUI
import AVFoundation
import UniformTypeIdentifiers

struct RoomView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var micDenied = false
    let room: GcRoom
    var isHome = false
    @State private var messages: [GcMessage] = []
    @State private var draft = ""
    @State private var sending = false
    @State private var preview: PreviewItem?
    @State private var photo: PhotosPickerItem?
    @State private var eventTask: Task<Void, Never>?
    @State private var replyTo: GcMessage?
    @State private var typingName: String?
    @State private var typingClearTask: Task<Void, Never>?
    @State private var lastTypingSent = Date.distantPast
    @State private var announcement: String
    @State private var title: String
    @State private var showSearch = false
    @State private var showManage = false
    @State private var showFileImporter = false
    @State private var streamText = ""
    @State private var toolHint: String?
    @State private var recorder: AVAudioRecorder?
    @State private var recording = false
    @State private var loadingEarlier = false

    init(room: GcRoom, isHome: Bool = false) {
        self.room = room
        self.isHome = isHome
        _announcement = State(initialValue: room.announcement ?? "")
        _title = State(initialValue: room.title)
    }

    struct PreviewItem: Identifiable {
        var id = UUID()
        var name: String
        var path: String
    }

    private var onlineCount: Int { room.members.filter { $0.online == true }.count }
    private var mentionCandidates: [GcMember] {
        guard let at = draft.lastIndex(of: "@") else { return [] }
        let tail = draft[draft.index(after: at)...]
        guard !tail.contains(" "), !tail.contains("\n") else { return [] }
        let q = String(tail).lowercased()
        var list = room.members.filter {
            q.isEmpty || $0.displayName.lowercased().hasPrefix(q) || $0.username.lowercased().hasPrefix(q)
        }
        if "daisy".hasPrefix(q) {
            list.insert(GcMember(id: 0, username: "daisy", displayName: "daisy"), at: 0)
        }
        return Array(list.prefix(6))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if !announcement.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "megaphone.fill").font(.caption)
                    Text(announcement).font(.footnote).lineLimit(2)
                    Spacer()
                }
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(Color.daisyYellow.opacity(0.22))
            }
            messageList
            if let typingName {
                HStack {
                    Text("\(typingName) 正在输入…").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                }.padding(.horizontal, 16).padding(.vertical, 3)
            }
            if !streamText.isEmpty || toolHint != nil {
                HStack(alignment: .top, spacing: 8) {
                    DaisyMark(size: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        if let toolHint {
                            Text(toolHint).font(.caption).foregroundStyle(.secondary)
                        }
                        if !streamText.isEmpty {
                            Text(streamText).font(.subheadline).lineLimit(6)
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, 14).padding(.vertical, 6)
                .background(.ultraThinMaterial)
            }
            if !mentionCandidates.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(mentionCandidates) { member in
                            Button("@\(member.displayName)") { completeMention(member) }
                                .buttonStyle(.bordered).controlSize(.small)
                        }
                    }.padding(.horizontal, 12).padding(.vertical, 6)
                }
            }
            if let replyTo {
                HStack(spacing: 8) {
                    Rectangle().fill(Color.daisyBlue).frame(width: 3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("引用 \(replyTo.senderName)").font(.caption.bold())
                        Text(replyTo.displayText).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Button { self.replyTo = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14).padding(.vertical, 6)
                .background(.ultraThinMaterial)
            }
            composer
        }
        .sheet(item: $preview) { item in PreviewView(name: item.name, path: item.path) }
        .sheet(isPresented: $showSearch) { SearchView(roomId: room.id) }
        .sheet(isPresented: $showManage) {
            RoomManageView(room: room, title: $title, announcement: $announcement) {
                dismiss()
            }.environmentObject(state)
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.item]) { result in
            if case .success(let url) = result { uploadPickedFile(url) }
        }
        .alert("需要麦克风权限", isPresented: $micDenied) {
            Button("去设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("取消", role: .cancel) {}
        } message: { Text("在系统设置里允许 daisy 使用麦克风，才能录语音消息。") }
        .onChange(of: photo) { item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let message = try? await APIClient.shared.uploadFile(
                       roomId: room.id, data: data, filename: "photo.jpg", mime: "image/jpeg") {
                    append(message)
                }
                photo = nil
            }
        }
        .onChange(of: draft) { value in
            guard !value.isEmpty, Date().timeIntervalSince(lastTypingSent) > 3 else { return }
            lastTypingSent = Date()
            Task { await APIClient.shared.typing(roomId: room.id) }
        }
        .task { await load() }
        .onDisappear { eventTask?.cancel() }
    }

    private var header: some View {
        HStack(spacing: 10) {
            if room.isPrivateAgent { DaisyMark(size: 34) }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.headline)
                Text(room.isPrivateAgent ? "和 daisy 私聊"
                     : "\(room.members.count) 人 · \(onlineCount) 在线")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button { showSearch = true } label: { Image(systemName: "magnifyingglass").iconHitTarget() }
                .accessibilityLabel("搜索聊天记录")
            if room.kind == "group" {
                Button { showManage = true } label: { Image(systemName: "ellipsis.circle").iconHitTarget() }
                    .accessibilityLabel("群管理")
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.ultraThinMaterial)
        .overlay(Divider(), alignment: .bottom)
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    if messages.count >= 20 {
                        Button(loadingEarlier ? "加载中…" : "加载更早消息") {
                            Task { await loadEarlier() }
                        }.font(.footnote).disabled(loadingEarlier)
                    }
                    if messages.isEmpty {
                        VStack(spacing: 12) {
                            DaisyMark(size: 64)
                            Text(isHome ? "今天想完成什么？" : "发第一条消息吧")
                                .font(.title3.bold())
                            if isHome {
                                ForEach(["帮我做一个网页", "查一下今天的新闻", "记住我喜欢喝美式"], id: \.self) { s in
                                    Button(s) { draft = s }.buttonStyle(.bordered)
                                }
                            }
                        }.padding(.top, 60)
                    }
                    ForEach(messages) { message in
                        MessageRow(
                            message: message,
                            mine: message.senderId == state.me?.id,
                            myId: state.me?.id ?? -1,
                            showRead: message.id == messages.last(where: { $0.senderId == state.me?.id })?.id,
                            onPreview: { name, path in preview = PreviewItem(name: name, path: path) },
                            onReply: { replyTo = message },
                            onRecall: { Task { await recall(message) } },
                            onReact: { emoji in Task { await react(message, emoji) } }
                        ).id(message.id)
                    }
                }.padding(14)
            }
            .onChange(of: messages.count) { _ in
                if let last = messages.last {
                    if reduceMotion { proxy.scrollTo(last.id, anchor: .bottom) }
                    else { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
            }
        }
    }

    private var composer: some View {
        HStack(spacing: 10) {
            PhotosPicker(selection: $photo, matching: .images) {
                Image(systemName: "photo").font(.title3).iconHitTarget()
            }
            .accessibilityLabel("发送图片")
            Button { showFileImporter = true } label: {
                Image(systemName: "paperclip").font(.title3).iconHitTarget()
            }
            .accessibilityLabel("发送文件")
            Button { toggleRecording() } label: {
                Image(systemName: recording ? "stop.circle.fill" : "mic.circle")
                    .font(.title2).iconHitTarget()
                    .foregroundStyle(recording ? .red : Color.daisyBlue)
            }
            .accessibilityLabel(recording ? "点击停止并发送" : "语音消息")
            TextField(room.isPrivateAgent ? "有问题，随便问" : "发消息… @daisy",
                      text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
            Button { Task { await send() } } label: {
                Image(systemName: "arrow.up.circle.fill").font(.largeTitle).iconHitTarget()
            }
            .accessibilityLabel("发送")
            .disabled(sending || draft.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    // MARK: actions

    private func completeMention(_ member: GcMember) {
        guard let at = draft.lastIndex(of: "@") else { return }
        draft = String(draft[...at]) + member.displayName + " "
    }

    private func append(_ message: GcMessage) {
        if let idx = messages.firstIndex(where: { $0.id == message.id }) {
            messages[idx] = message
        } else {
            messages.append(message)
            messages.sort { $0.id < $1.id }
        }
    }

    private func load() async {
        messages = (try? await APIClient.shared.messages(roomId: room.id)) ?? []
        await APIClient.shared.markRead(roomId: room.id, messageId: messages.last?.id)
        eventTask?.cancel()
        eventTask = Task {
            await APIClient.shared.streamEvents { event in
                Task { @MainActor in handle(event) }
            }
        }
    }

    private func loadEarlier() async {
        guard let first = messages.first else { return }
        loadingEarlier = true
        defer { loadingEarlier = false }
        if let earlier = try? await APIClient.shared.messages(roomId: room.id, before: first.id) {
            let known = Set(messages.map(\.id))
            messages = earlier.filter { !known.contains($0.id) } + messages
        }
    }

    private func handle(_ event: [String: Any]) {
        let type = event["type"] as? String ?? ""
        let eventRoom = event["room_id"] as? Int
        switch type {
        case "message", "room_message", "recall", "reaction":
            guard let raw = event["message"] as? [String: Any],
                  let data = try? JSONSerialization.data(withJSONObject: raw),
                  let message = try? JSONDecoder().decode(GcMessage.self, from: data),
                  message.roomId == room.id else { return }
            append(message)
            if type == "message" || type == "room_message" {
                streamText = ""; toolHint = nil
                Task { await APIClient.shared.markRead(roomId: room.id, messageId: message.id) }
            }
        case "typing":
            guard eventRoom == room.id,
                  (event["user_id"] as? Int) != state.me?.id,
                  let name = event["sender_name"] as? String else { return }
            typingName = name
            typingClearTask?.cancel()
            typingClearTask = Task {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                if !Task.isCancelled { typingName = nil }
            }
        case "delta":
            guard eventRoom == room.id else { return }
            streamText += event["text"] as? String ?? event["delta"] as? String ?? ""
        case "tool_hint":
            guard eventRoom == room.id else { return }
            toolHint = event["text"] as? String ?? event["hint"] as? String ?? "daisy 正在处理…"
        case "stream_end":
            streamText = ""; toolHint = nil
        case "announcement":
            guard eventRoom == room.id else { return }
            announcement = event["announcement"] as? String ?? announcement
        case "room_update":
            guard eventRoom == room.id else { return }
            if let t = event["title"] as? String { title = t }
            Task { await state.refreshRooms() }
        case "read":
            guard eventRoom == room.id,
                  let uid = event["user_id"] as? Int,
                  let mid = event["message_id"] as? Int else { return }
            for i in messages.indices where messages[i].id <= mid {
                var readBy = messages[i].readBy ?? []
                if !readBy.contains(uid) { readBy.append(uid) }
                messages[i].readBy = readBy
                messages[i].readCount = readBy.count
            }
        case "presence", "member_left":
            Task { await state.refreshRooms() }
        default:
            break
        }
    }

    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        sending = true
        defer { sending = false }
        do {
            let message = try await APIClient.shared.send(
                roomId: room.id, content: text, replyToId: replyTo?.id)
            draft = ""; replyTo = nil
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            append(message)
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if let fresh = try? await APIClient.shared.messages(roomId: room.id, after: messages.last?.id) {
                fresh.forEach(append)
            }
        } catch {
            state.errorMessage = error.localizedDescription
        }
    }

    private func recall(_ message: GcMessage) async {
        if let updated = try? await APIClient.shared.recall(messageId: message.id) {
            append(updated)
        }
    }

    private func react(_ message: GcMessage, _ emoji: String) async {
        if let updated = try? await APIClient.shared.react(messageId: message.id, emoji: emoji) {
            append(updated)
        }
    }

    private func uploadPickedFile(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return }
        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType
            ?? "application/octet-stream"
        Task {
            if let message = try? await APIClient.shared.uploadFile(
                roomId: room.id, data: data, filename: url.lastPathComponent, mime: mime) {
                append(message)
            }
        }
    }

    private func toggleRecording() {
        if recording {
            recorder?.stop()
            recording = false
            guard let url = recorder?.url, let data = try? Data(contentsOf: url) else { return }
            Task {
                if let message = try? await APIClient.shared.uploadFile(
                    roomId: room.id, data: data,
                    filename: "voice-\(Int(Date().timeIntervalSince1970)).m4a", mime: "audio/mp4") {
                    append(message)
                }
            }
            return
        }
        let requestPermission: (@escaping (Bool) -> Void) -> Void = { handler in
            if #available(iOS 17.0, *) {
                AVAudioApplication.requestRecordPermission(completionHandler: handler)
            } else {
                AVAudioSession.sharedInstance().requestRecordPermission(handler)
            }
        }
        requestPermission { granted in
            guard granted else {
                DispatchQueue.main.async { micDenied = true }
                return
            }
            DispatchQueue.main.async {
                do {
                    let session = AVAudioSession.sharedInstance()
                    try session.setCategory(.playAndRecord, mode: .default)
                    try session.setActive(true)
                    let url = FileManager.default.temporaryDirectory
                        .appendingPathComponent("voice-\(UUID().uuidString).m4a")
                    let settings: [String: Any] = [
                        AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                        AVSampleRateKey: 44100,
                        AVNumberOfChannelsKey: 1,
                        AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
                    ]
                    recorder = try AVAudioRecorder(url: url, settings: settings)
                    recorder?.record()
                    recording = true
                } catch {
                    state.errorMessage = "录音启动失败"
                }
            }
        }
    }
}

// MARK: - Message row

struct MessageRow: View {
    let message: GcMessage
    let mine: Bool
    var myId: Int = -1
    var showRead = false
    var onPreview: (String, String) -> Void
    var onReply: () -> Void = {}
    var onRecall: () -> Void = {}
    var onReact: (String) -> Void = { _ in }
    @State private var fileImage: UIImage?
    @State private var player: AVPlayer?
    @State private var playing = false

    private static let reactionEmojis = ["👍", "❤️", "😂", "🎉", "👀", "🙏"]
    private var isAudio: Bool { message.file?.mime.hasPrefix("audio/") == true }
    private var isImage: Bool { message.file?.mime.hasPrefix("image/") == true }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if mine { Spacer(minLength: 48) }
            if !mine {
                if message.senderName == "daisy" {
                    DaisyMark(size: 30)
                } else {
                    Circle().fill(Color.daisyBlue)
                        .frame(width: 30, height: 30)
                        .overlay(Image(systemName: "person.fill").foregroundStyle(.white).font(.caption))
                }
            }
            VStack(alignment: mine ? .trailing : .leading, spacing: 6) {
                if !mine {
                    Text(message.senderName).font(.caption).foregroundStyle(.secondary)
                }
                if message.recalled == true {
                    Text("消息已撤回").font(.footnote).foregroundStyle(.secondary)
                } else {
                    if let reply = message.replyTo {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(reply.senderName).font(.caption.bold())
                            Text(reply.content).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Color(.tertiarySystemBackground),
                                    in: RoundedRectangle(cornerRadius: 10))
                    }
                    if !message.displayText.isEmpty {
                        Text(message.displayText)
                            .padding(.horizontal, 13).padding(.vertical, 9)
                            .background(mine ? Color.daisyBlue : Color(.secondarySystemBackground),
                                        in: RoundedRectangle(cornerRadius: 18))
                            .foregroundStyle(mine ? .white : .primary)
                            .textSelection(.enabled)
                    }
                    ForEach(message.previewLinks, id: \.path) { link in
                        Button { onPreview(link.name, link.path) } label: {
                            Label(link.name, systemImage: "eye.fill")
                                .font(.footnote.bold())
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                        }
                    }
                    if let file = message.file { fileView(file) }
                    if let reactions = message.reactions, !reactions.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(reactions, id: \.emoji) { reaction in
                                Button { onReact(reaction.emoji) } label: {
                                    Text("\(reaction.emoji) \(reaction.count)")
                                        .font(.caption)
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(
                                            reaction.users.contains(myId)
                                                ? Color.daisyBlue.opacity(0.25)
                                                : Color(.secondarySystemBackground),
                                            in: Capsule())
                                }
                            }
                        }
                    }
                    if mine && showRead {
                        Text((message.readCount ?? 0) > 0 ? "已读 \(message.readCount ?? 0)" : "未读")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            if !mine { Spacer(minLength: 48) }
        }
        .accessibilityActions {
            Button("引用") { onReply() }
            Button("复制") { UIPasteboard.general.string = message.displayText }
            if mine { Button("撤回") { onRecall() } }
        }
        .contextMenu {
            Button { onReply() } label: { Label("引用", systemImage: "arrowshape.turn.up.left") }
            Menu {
                ForEach(Self.reactionEmojis, id: \.self) { emoji in
                    Button(emoji) { onReact(emoji) }
                }
            } label: { Label("回应", systemImage: "face.smiling") }
            Button {
                UIPasteboard.general.string = message.displayText
            } label: { Label("复制", systemImage: "doc.on.doc") }
            if mine {
                Button(role: .destructive) { onRecall() } label: {
                    Label("撤回", systemImage: "arrow.uturn.backward")
                }
            }
        }
        .task(id: message.file?.id) {
            guard isImage, let file = message.file,
                  let data = try? await APIClient.shared.fileData(fileId: file.id) else { return }
            fileImage = UIImage(data: data)
        }
    }

    @ViewBuilder
    private func fileView(_ file: GcFile) -> some View {
        if isImage, let fileImage {
            Image(uiImage: fileImage).resizable().scaledToFit()
                .frame(maxWidth: 240, maxHeight: 240)
                .clipShape(RoundedRectangle(cornerRadius: 14))
        } else if isAudio {
            Button { togglePlay(file) } label: {
                Label(playing ? "暂停语音" : "播放语音",
                      systemImage: playing ? "pause.circle.fill" : "play.circle.fill")
                    .font(.footnote.bold())
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
            }
        } else {
            Label("\(file.name) · \(max(1, file.size / 1024)) KB", systemImage: "doc.fill")
                .font(.footnote)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private func togglePlay(_ file: GcFile) {
        if playing {
            player?.pause(); playing = false; return
        }
        Task {
            guard let data = try? await APIClient.shared.fileData(fileId: file.id) else { return }
            let ext = (file.name as NSString).pathExtension.isEmpty ? "m4a" : (file.name as NSString).pathExtension
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("gc-file-\(file.id).\(ext)")
            try? data.write(to: url)
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            try? AVAudioSession.sharedInstance().setActive(true)
            player = AVPlayer(url: url)
            player?.play()
            playing = true
        }
    }
}

// MARK: - Search

struct SearchView: View {
    let roomId: Int
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var micDenied = false
    @State private var query = ""
    @State private var results: [GcMessage] = []
    @State private var searched = false

    var body: some View {
        NavigationStack {
            List(results) { message in
                VStack(alignment: .leading, spacing: 2) {
                    Text(message.senderName).font(.caption).foregroundStyle(.secondary)
                    Text(message.displayText).font(.subheadline)
                }
            }
            .overlay {
                if searched && results.isEmpty {
                    Text("没找到相关消息").foregroundStyle(.secondary)
                }
            }
            .navigationTitle("搜索聊天记录")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "搜索聊天")
            .onSubmit(of: .search) {
                Task {
                    results = (try? await APIClient.shared.search(roomId: roomId, query: query)) ?? []
                    searched = true
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Group management

struct RoomManageView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var micDenied = false
    let room: GcRoom
    @Binding var title: String
    @Binding var announcement: String
    var onLeft: () -> Void
    @State private var editTitle = ""
    @State private var editAnnouncement = ""
    @State private var inviteText: String?
    @State private var confirmLeave = false
    @State private var dmRoom: GcRoom?

    private var isOwner: Bool { room.myRole == "owner" }

    var body: some View {
        NavigationStack {
            Form {
                Section("群信息") {
                    TextField("群名", text: $editTitle)
                    Button("保存群名") {
                        Task {
                            try? await APIClient.shared.rename(roomId: room.id, title: editTitle)
                            title = editTitle
                            await state.refreshRooms()
                        }
                    }.disabled(editTitle.isEmpty || editTitle == title)
                    TextField("群公告", text: $editAnnouncement, axis: .vertical)
                        .lineLimit(2...4)
                    Button("保存公告") {
                        Task {
                            try? await APIClient.shared.setAnnouncement(
                                roomId: room.id, text: editAnnouncement)
                            announcement = editAnnouncement
                            await state.refreshRooms()
                        }
                    }.disabled(editAnnouncement == announcement)
                }
                Section("邀请") {
                    Button("生成邀请码") {
                        Task {
                            if let invite = try? await APIClient.shared.invite(roomId: room.id) {
                                inviteText = "邀请你加入 daisy 群聊「\(title)」\n"
                                    + "https://daisy-shan.duckdns.org\n邀请码：\(invite.code)（\(invite.days) 天内有效）"
                            }
                        }
                    }
                    if let inviteText {
                        Text(inviteText).font(.footnote).textSelection(.enabled)
                        Button("复制邀请文本") { UIPasteboard.general.string = inviteText }
                    }
                }
                Section("成员（\(room.members.count)）") {
                    ForEach(room.members) { member in
                        HStack(spacing: 10) {
                            Circle()
                                .fill(member.online == true ? Color.green : Color.gray.opacity(0.4))
                                .frame(width: 9, height: 9)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(member.displayName)
                                Text(member.role == "owner" ? "群主" : "@\(member.username)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if member.id != state.me?.id {
                                Menu {
                                    Button("悄悄话") { openDm(member) }
                                    if isOwner {
                                        Button("转让群主") {
                                            Task {
                                                try? await APIClient.shared.transfer(
                                                    roomId: room.id, userId: member.id)
                                                await state.refreshRooms()
                                            }
                                        }
                                        Button("移出群聊", role: .destructive) {
                                            Task {
                                                try? await APIClient.shared.kick(
                                                    roomId: room.id, userId: member.id)
                                                await state.refreshRooms()
                                            }
                                        }
                                    }
                                } label: { Image(systemName: "ellipsis") }
                            }
                        }
                    }
                }
                Section {
                    Button("退出群聊", role: .destructive) { confirmLeave = true }
                }
            }
            .navigationTitle("群管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .confirmationDialog("退出这个群？", isPresented: $confirmLeave) {
                Button("退出", role: .destructive) {
                    Task {
                        try? await APIClient.shared.leave(roomId: room.id)
                        await state.refreshRooms()
                        dismiss()
                        onLeft()
                    }
                }
                Button("取消", role: .cancel) {}
            }
            .sheet(item: $dmRoom) { dm in
                NavigationStack { RoomView(room: dm) }.environmentObject(state)
            }
            .onAppear {
                editTitle = title
                editAnnouncement = announcement
            }
        }
    }

    private func openDm(_ member: GcMember) {
        Task {
            guard let roomId = try? await APIClient.shared.openDm(userId: member.id) else { return }
            await state.refreshRooms()
            dmRoom = state.rooms.first { $0.id == roomId }
        }
    }
}
