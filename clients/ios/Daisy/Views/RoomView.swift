import SwiftUI
import PhotosUI
import AVFoundation
import UniformTypeIdentifiers

// Chat room aligned 1:1 with web GroupChatRoom.tsx + groupchat.css:
// 14pt/20 bubble text, px-3.5 py-2, radius 18 with 6pt tail corner,
// own bubble warm paper #f8ede0 (dark #39332f), daisy/peer card white
// with hairline border, 36pt avatars, grouped consecutive messages,
// >10min / cross-day time dividers, glass composer radius 22.

private extension Color {
    /// --style-message warm paper (theme-styles.css).
    static func gcWarm(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0x39 / 255, green: 0x33 / 255, blue: 0x2F / 255)
            : Color(red: 0xF8 / 255, green: 0xED / 255, blue: 0xE0 / 255)
    }
    /// --background paper 36 33% 98% / dark 0 0% 12.16%.
    static func gcPaper(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.122, green: 0.122, blue: 0.122)
            : Color(red: 0.992, green: 0.980, blue: 0.965)
    }
    /// Member color hex from the API ("#RRGGBB"), accent fallback.
    init(gcHex hex: String?) {
        var value: UInt64 = 0
        let cleaned = (hex ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard cleaned.count == 6, Scanner(string: cleaned).scanHexInt64(&value) else {
            self = .daisyBlue
            return
        }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255)
    }
}

/// Glass layer for the composer / popovers: Liquid Glass on iOS 26+,
/// ultra-thin material + hairline + soft shadow before that
/// (web GlassLayer surface="hybrid").
private struct GcGlassModifier: ViewModifier {
    var radius: CGFloat = 22
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(
                .regular.interactive(), in: RoundedRectangle(cornerRadius: radius))
        } else {
            content
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius))
                .overlay(
                    RoundedRectangle(cornerRadius: radius)
                        .stroke(Color.primary.opacity(0.10), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.10), radius: 14, y: 5)
        }
    }
}

struct RoomView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var micDenied = false
    let room: GcRoom
    var isHome = false
    @State private var messages: [GcMessage] = []
    @State private var draft = ""
    @State private var sending = false
    @State private var photo: PhotosPickerItem?
    @State private var eventTask: Task<Void, Never>?
    @State private var replyTo: GcMessage?
    @State private var typingNames: [String] = []
    @State private var typingTasks: [String: Task<Void, Never>] = [:]
    @State private var lastTypingSent = Date.distantPast
    @State private var announcement: String
    @State private var title: String
    @State private var showSearch = false
    @State private var showManage = false
    @State private var showFileImporter = false
    @State private var showPhotoPicker = false
    @State private var streamText = ""
    @State private var toolHint: String?
    @State private var recorder: AVAudioRecorder?
    @State private var recording = false
    @State private var loadingEarlier = false
    @State private var flashId: Int?
    @FocusState private var composerFocused: Bool

    init(room: GcRoom, isHome: Bool = false) {
        self.room = room
        self.isHome = isHome
        _announcement = State(initialValue: room.announcement ?? "")
        _title = State(initialValue: room.title)
    }

    private var isGroup: Bool { room.kind == "group" }
    private var onlineCount: Int {
        room.members.filter { $0.online == true || $0.id == state.me?.id }.count
    }
    private var subtitle: String {
        if room.isPrivateAgent { return "和 daisy 悄悄话" }
        if isGroup { return "\(room.members.count) 人 (\(onlineCount) 在线)" }
        let other = room.members.first { $0.id != state.me?.id }
        return other?.online == true ? "在线" : "离线"
    }

    /// Web mentionQuery: /@([\w.-]*)$/ on the draft tail.
    private var mentionCandidates: [GcMember] {
        guard let match = draft.range(
            of: #"@[\w.-]*$"#, options: .regularExpression) else { return [] }
        let q = String(draft[match].dropFirst()).lowercased()
        var list = room.members.filter {
            $0.id != state.me?.id
                && ($0.username.lowercased().hasPrefix(q)
                    || $0.displayName.lowercased().contains(q))
        }
        if "daisy".hasPrefix(q) {
            list.insert(GcMember(id: 0, username: "daisy", displayName: "daisy"), at: 0)
        }
        return Array(list.prefix(6))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if !announcement.isEmpty { announcementBar }
            messageList
            composerArea
        }
        .background(Color.gcPaper(colorScheme))
        .sheet(isPresented: $showSearch) { SearchView(roomId: room.id) }
        .sheet(isPresented: $showManage) {
            RoomManageView(room: room, title: $title, announcement: $announcement) {
                dismiss()
            }.environmentObject(state)
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $photo, matching: .images)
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
            guard !value.isEmpty, Date().timeIntervalSince(lastTypingSent) > 2.5 else { return }
            lastTypingSent = Date()
            Task { await APIClient.shared.typing(roomId: room.id) }
        }
        .task { await load() }
        .onDisappear { eventTask?.cancel() }
    }

    // Web header: px-3 py-2.5, heading 13/20 semibold, micro subtitle,
    // 36pt ghost icon buttons (16 search / 18 more), bottom hairline.
    private var header: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button { showSearch = true } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16))
                    .frame(width: 36, height: 36)
                    .iconHitTarget()
            }
            .accessibilityLabel("搜索消息")
            Button { showManage = true } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .iconHitTarget()
            }
            .accessibilityLabel("群设置")
        }
        .foregroundStyle(Color.primary.opacity(0.85))
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .overlay(Divider().opacity(0.6), alignment: .bottom)
    }

    // Web announcement: warm paper at 60%, px-4 py-2, label text with
    // semibold "群公告：" prefix, bottom hairline. No icon.
    private var announcementBar: some View {
        Text(announcementText)
            .font(.system(size: 12, weight: .medium))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color.gcWarm(colorScheme).opacity(0.6))
            .overlay(Divider().opacity(0.5), alignment: .bottom)
    }

    private var announcementText: AttributedString {
        var label = AttributedString("群公告：")
        label.font = .system(size: 12, weight: .semibold)
        return label + AttributedString(announcement)
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            GeometryReader { geo in
                ScrollView {
                    LazyVStack(spacing: 4) {
                        if messages.count >= 20 {
                            Button(loadingEarlier ? "加载中…" : "加载更早的消息") {
                                Task { await loadEarlier() }
                            }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                            .disabled(loadingEarlier)
                            .padding(.bottom, 8)
                        }
                        if messages.isEmpty { emptyState }
                        ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                            messageEntry(index: index, message: message,
                                         width: geo.size.width, proxy: proxy)
                        }
                        if !streamText.isEmpty { streamBubble(width: geo.size.width) }
                        if !typingNames.isEmpty { typingRow }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 12)
                }
            }
            .onChange(of: messages.count) { _ in
                if let last = messages.last {
                    if reduceMotion { proxy.scrollTo(last.id, anchor: .bottom) }
                    else { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
            }
        }
    }

    @ViewBuilder
    private func messageEntry(
        index: Int, message: GcMessage, width: CGFloat, proxy: ScrollViewProxy
    ) -> some View {
        let prev = index > 0 ? messages[index - 1] : nil
        let showDivider = prev == nil
            || message.createdAt - (prev?.createdAt ?? 0) > 600
            || !Calendar.current.isDate(
                Date(timeIntervalSince1970: message.createdAt),
                inSameDayAs: Date(timeIntervalSince1970: prev?.createdAt ?? 0))
        let grouped = prev != nil && prev?.senderId == message.senderId && !showDivider
        VStack(spacing: 0) {
            if showDivider {
                Text(Self.dividerText(message.createdAt))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 10)
            }
            MessageRow(
                message: message,
                mine: message.senderId == state.me?.id,
                myId: state.me?.id ?? -1,
                member: room.members.first { $0.id == message.senderId },
                grouped: grouped,
                showName: isGroup || message.senderId == 0,
                showRead: message.id == messages.last(where: {
                    $0.senderId == state.me?.id
                })?.id,
                containerWidth: width,
                flashing: flashId == message.id,
                onJump: { id in jump(to: id, proxy: proxy) },
                onReply: { replyTo = message; composerFocused = true },
                onRecall: { Task { await recall(message) } },
                onReact: { emoji in Task { await react(message, emoji) } }
            )
            .padding(.top, grouped ? 0 : 8)
        }
        .id(message.id)
    }

    /// Web formatDivider: 今天/昨天 HH:mm, else M月d日 HH:mm.
    static func dividerText(_ epoch: Double) -> String {
        let date = Date(timeIntervalSince1970: epoch)
        let clock = DateFormatter()
        clock.dateFormat = "HH:mm"
        let time = clock.string(from: date)
        if Calendar.current.isDateInToday(date) { return "今天 \(time)" }
        if Calendar.current.isDateInYesterday(date) { return "昨天 \(time)" }
        let day = DateFormatter()
        day.dateFormat = "M月d日"
        return "\(day.string(from: date)) \(time)"
    }

    private func jump(to id: Int, proxy: ScrollViewProxy) {
        withAnimation(reduceMotion ? nil : .easeInOut) {
            proxy.scrollTo(id, anchor: .center)
        }
        flashId = id
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if flashId == id { flashId = nil }
        }
    }

    // Web empty state: 56pt mark, title, hint, suggestion pills.
    private var emptyState: some View {
        VStack(spacing: 12) {
            DaisyMark(size: 56).opacity(0.9)
            Text(room.isPrivateAgent
                 ? "你好 \(state.me?.displayName ?? "")，我是 daisy"
                 : "还没有消息，和 daisy 打个招呼吧")
                .font(.system(size: 17, weight: .semibold))
                .multilineTextAlignment(.center)
            if room.isPrivateAgent {
                Text("问我任何事，或让我帮你做点东西。")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                ForEach(["你能帮我做什么？", "帮我做一个简单网页"], id: \.self) { text in
                    Button(text) {
                        draft = isGroup ? "@daisy \(text)" : text
                        composerFocused = true
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Color(.systemBackground), in: Capsule())
                    .overlay(Capsule().stroke(Color.primary.opacity(0.14), lineWidth: 0.5))
                }
            }
        }
        .padding(.vertical, 56)
        .frame(maxWidth: .infinity)
    }

    private func streamBubble(width: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 8) {
            GcAvatar(name: "daisy", member: nil, daisy: true, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                if let toolHint {
                    Text(toolHint)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(streamText)
                    .font(.system(size: 14))
                    .lineSpacing(3)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(
                        Color(.systemBackground),
                        in: UnevenRoundedRectangle(cornerRadii: .init(
                            topLeading: 18, bottomLeading: 6,
                            bottomTrailing: 18, topTrailing: 18)))
                    .overlay(
                        UnevenRoundedRectangle(cornerRadii: .init(
                            topLeading: 18, bottomLeading: 6,
                            bottomTrailing: 18, topTrailing: 18))
                            .stroke(Color.primary.opacity(0.10), lineWidth: 0.5))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .padding(.top, 8)
    }

    // Web typing row: micro secondary, tool hint truncated, 3 dots
    // bouncing 1.2s staggered (static under Reduce Motion).
    private var typingRow: some View {
        HStack(spacing: 6) {
            Text(typingNames == ["daisy"]
                 ? "daisy 正在思考…"
                 : "\(typingNames.joined(separator: "、")) 正在输入…")
                .font(.system(size: 11, weight: .medium))
            if let toolHint, typingNames.contains("daisy") {
                Text(toolHint)
                    .font(.system(size: 11, weight: .medium))
                    .opacity(0.8)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            TypingDots(reduceMotion: reduceMotion)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 8)
        .padding(.top, 8)
    }

    // MARK: Composer (web: px-3 pt-1.5 pb-safe, glass radius 22,
    // px-2 py-1.5, items-end gap-1; mention popover above, reply bar
    // above the glass)

    private var composerArea: some View {
        VStack(spacing: 6) {
            if let replyTo { replyBar(replyTo) }
            composer
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 12)
        .overlay(alignment: .topLeading) {
            if !mentionCandidates.isEmpty {
                mentionPopover
                    .offset(y: -mentionPopoverHeight - 8)
                    .padding(.leading, 12)
            }
        }
    }

    private var mentionPopoverHeight: CGFloat {
        CGFloat(mentionCandidates.count) * 52
    }

    // Web popover: w-56, radius-panel, border, shadow-lg; rows px-3
    // py-2 with 28pt avatar, label + micro @username.
    private var mentionPopover: some View {
        VStack(spacing: 0) {
            ForEach(mentionCandidates) { member in
                Button { completeMention(member) } label: {
                    HStack(spacing: 8) {
                        GcAvatar(name: member.displayName,
                                 member: member.username == "daisy" ? nil : member,
                                 daisy: member.username == "daisy", size: 28)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(member.displayName)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                            Text("@\(member.username)")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(width: 224)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 22))
        .overlay(
            RoundedRectangle(cornerRadius: 22)
                .stroke(Color.primary.opacity(0.12), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.16), radius: 18, y: 8)
    }

    // Web reply bar: fg 5% fill, radius-control, px-3 py-1.5, micro,
    // single-line truncate, 14pt x.
    private func replyBar(_ message: GcMessage) -> some View {
        HStack(spacing: 8) {
            Text("引用 \(message.senderName) 的消息：\(message.displayText)")
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            Button { replyTo = nil } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("取消引用")
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .padding(.vertical, 2)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 4) {
            Menu {
                Button { showPhotoPicker = true } label: {
                    Label("图片", systemImage: "photo")
                }
                Button { showFileImporter = true } label: {
                    Label("文件", systemImage: "doc")
                }
            } label: {
                Image(systemName: "paperclip")
                    .font(.system(size: 18))
                    .frame(width: 36, height: 36)
                    .contentShape(Circle())
            }
            .accessibilityLabel("附件")
            if !room.isPrivateAgent {
                Button {
                    if !draft.contains("@daisy") { draft = "@daisy " + draft }
                    composerFocused = true
                } label: {
                    Image(systemName: "sparkle")
                        .font(.system(size: 18))
                        .frame(width: 36, height: 36)
                        .contentShape(Circle())
                }
                .accessibilityLabel("叫 daisy")
            }
            TextField("发消息… @daisy", text: $draft, axis: .vertical)
                .font(.system(size: 16))
                .lineLimit(1...5)
                .focused($composerFocused)
                .padding(.horizontal, 4)
                .padding(.vertical, 8)
            if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button { toggleRecording() } label: {
                    Image(systemName: "mic")
                        .font(.system(size: 18))
                        .frame(width: 36, height: 36)
                        .foregroundStyle(recording ? Color.white : Color.primary)
                        .background(recording ? Color.red : Color.clear, in: Circle())
                        .contentShape(Circle())
                }
                .accessibilityLabel(recording ? "点击停止并发送" : "语音消息")
            } else {
                Button { Task { await send() } } label: {
                    Text("发送")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(height: 32)
                        .background(Color.daisyBlue, in: Capsule())
                }
                .padding(.bottom, 2)
                .disabled(sending)
                .accessibilityLabel("发送")
            }
        }
        .foregroundStyle(Color.primary)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .modifier(GcGlassModifier(radius: 22))
    }

    // MARK: actions

    private func completeMention(_ member: GcMember) {
        draft = draft.replacingOccurrences(
            of: #"@[\w.-]*$"#, with: "@\(member.username) ",
            options: .regularExpression)
        composerFocused = true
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
                typingNames.removeAll { $0 == message.senderName }
                Task { await APIClient.shared.markRead(roomId: room.id, messageId: message.id) }
            }
        case "typing":
            guard eventRoom == room.id,
                  (event["user_id"] as? Int) != state.me?.id,
                  let name = event["sender_name"] as? String else { return }
            if !typingNames.contains(name) { typingNames.append(name) }
            typingTasks[name]?.cancel()
            typingTasks[name] = Task {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                if !Task.isCancelled { typingNames.removeAll { $0 == name } }
            }
        case "delta":
            guard eventRoom == room.id else { return }
            streamText += event["text"] as? String ?? event["delta"] as? String ?? ""
        case "tool_hint", "file_edit":
            guard eventRoom == room.id else { return }
            let hint = event["text"] as? String ?? event["hint"] as? String
                ?? event["content"] as? String
            toolHint = hint.map { String($0.prefix(120)) } ?? "daisy 正在处理…"
            if !typingNames.contains("daisy") { typingNames.append("daisy") }
        case "stream_end":
            streamText = ""; toolHint = nil
            typingNames.removeAll { $0 == "daisy" }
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

// MARK: - Avatar (web shared.tsx: 36 md / 28 sm, daisy warm circle
// with mark at 78%, member color + white silhouette, photo if set)

struct GcAvatar: View {
    let name: String
    var member: GcMember? = nil
    var daisy = false
    var size: CGFloat = 36
    @Environment(\.colorScheme) private var colorScheme
    @State private var image: UIImage?

    var body: some View {
        Group {
            if daisy {
                ZStack {
                    Circle().fill(Color.gcWarm(colorScheme))
                    DaisyMark(size: size * 0.78)
                }
                .overlay(Circle().stroke(Color.primary.opacity(0.12), lineWidth: 0.5))
            } else if let image {
                Image(uiImage: image).resizable().scaledToFill()
                    .clipShape(Circle())
            } else {
                Circle().fill(Color(gcHex: member?.color))
                    .overlay(
                        Image(systemName: "person.fill")
                            .font(.system(size: size * 0.52))
                            .foregroundStyle(.white)
                            .offset(y: size * 0.08))
                    .clipShape(Circle())
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task(id: member?.id) {
            guard !daisy, member?.hasAvatar == true, let id = member?.id,
                  let data = await APIClient.shared.avatarData(userId: id) else { return }
            image = UIImage(data: data)
        }
    }
}

private struct TypingDots: View {
    let reduceMotion: Bool
    @State private var phase = false

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .frame(width: 4, height: 4)
                    .opacity(reduceMotion ? 0.5 : (phase ? 1 : 0.25))
                    .offset(y: reduceMotion ? 0 : (phase ? -2 : 0))
                    .animation(
                        reduceMotion ? nil
                            : .easeInOut(duration: 0.6)
                                .repeatForever(autoreverses: true)
                                .delay(Double(i) * 0.15),
                        value: phase)
            }
        }
        .onAppear { phase = true }
        .accessibilityHidden(true)
    }
}

// MARK: - Message row

struct MessageRow: View {
    let message: GcMessage
    let mine: Bool
    var myId: Int = -1
    var member: GcMember? = nil
    var grouped = false
    var showName = true
    var showRead = false
    var containerWidth: CGFloat = 390
    var flashing = false
    var onJump: (Int) -> Void = { _ in }
    var onReply: () -> Void = {}
    var onRecall: () -> Void = {}
    var onReact: (String) -> Void = { _ in }
    @Environment(\.colorScheme) private var colorScheme

    private static let reactionEmojis = ["👍", "❤️", "😂", "🎉", "👀", "🙏"]
    private var isDaisy: Bool { message.senderId == 0 }
    private var hasPreview: Bool {
        message.file != nil || !message.previewLinks.isEmpty
    }
    /// Web column max-w: 82% text, 94% with file/preview (mobile).
    private var maxBubbleWidth: CGFloat {
        containerWidth * (hasPreview ? 0.94 : 0.82) - (mine ? 8 : 52)
    }
    private var canRecall: Bool {
        mine && message.recalled != true && message.id > 0
            && Date().timeIntervalSince1970 - message.createdAt < 120
    }
    private var bubbleShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(cornerRadii: .init(
            topLeading: 18,
            bottomLeading: mine ? 18 : 6,
            bottomTrailing: mine ? 6 : 18,
            topTrailing: 18))
    }
    private var bubbleFill: Color {
        if message.kind == "error" { return Color.red.opacity(0.08) }
        if mine { return Color.gcWarm(colorScheme) }
        return Color(.systemBackground)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if mine { Spacer(minLength: 0) }
            if !mine {
                // Grouped rows keep the 36pt column, avatar hidden.
                if grouped {
                    Color.clear.frame(width: 36, height: 1)
                } else {
                    GcAvatar(name: message.senderName, member: member,
                             daisy: isDaisy, size: 36)
                }
            }
            VStack(alignment: mine ? .trailing : .leading, spacing: 0) {
                if !mine && !grouped && showName { nameRow }
                bubble
                reactionsRow
                if mine && showRead && message.recalled != true {
                    Text((message.readCount ?? 0) > 0
                         ? "\(message.readCount ?? 0) 人已读" : "未读")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                        .padding(.top, 2)
                }
            }
            .frame(maxWidth: maxBubbleWidth, alignment: mine ? .trailing : .leading)
            if !mine { Spacer(minLength: 0) }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(
            flashing ? Color.daisyBlue.opacity(0.14) : Color.clear,
            in: RoundedRectangle(cornerRadius: 22))
        .animation(.easeOut(duration: 0.4), value: flashing)
        .accessibilityActions {
            Button("引用") { onReply() }
            Button("复制") { UIPasteboard.general.string = message.content }
            if canRecall { Button("撤回") { onRecall() } }
        }
        .contextMenu {
            if message.id > 0 && message.recalled != true {
                Menu {
                    ForEach(Self.reactionEmojis, id: \.self) { emoji in
                        Button(emoji) { onReact(emoji) }
                    }
                } label: { Label("回应", systemImage: "face.smiling") }
                Button { onReply() } label: {
                    Label("引用", systemImage: "arrowshape.turn.up.left")
                }
                Button {
                    UIPasteboard.general.string = message.content
                } label: { Label("复制", systemImage: "doc.on.doc") }
                if canRecall {
                    Button(role: .destructive) { onRecall() } label: {
                        Label("撤回", systemImage: "trash")
                    }
                }
            }
        }
    }

    // Web name row: micro secondary, px-1 mb-0.5, owner pill fg 7%.
    private var nameRow: some View {
        HStack(spacing: 6) {
            Text(message.senderName)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            if member?.role == "owner" {
                Text("群主")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Color.primary.opacity(0.07), in: Capsule())
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 2)
    }

    private var bubble: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let reply = message.replyTo, message.recalled != true {
                quoteBlock(reply)
            }
            if message.recalled == true {
                Text("撤回了一条消息")
                    .italic()
                    .opacity(0.7)
            } else if let file = message.file {
                PreviewCardView(name: file.name, mime: file.mime, size: file.size) {
                    try await APIClient.shared.fileData(fileId: file.id)
                }
                if message.kind != "file" && !message.displayText.isEmpty {
                    messageText.padding(.top, 6)
                }
            } else {
                if !message.displayText.isEmpty { messageText }
                ForEach(Array(message.previewLinks.prefix(4).enumerated()),
                        id: \.offset) { _, link in
                    PreviewCardView(name: (link.path as NSString).lastPathComponent) {
                        try await APIClient.shared.previewData(path: link.path)
                    }
                }
            }
        }
        .font(.system(size: 14))
        .lineSpacing(3)
        .foregroundStyle(message.kind == "error" ? Color.red : Color.primary)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: hasPreview ? .infinity : nil, alignment: .leading)
        .background(bubbleFill, in: bubbleShape)
        .overlay(
            bubbleShape.stroke(
                message.kind == "error"
                    ? Color.red.opacity(0.25)
                    : Color.primary.opacity(mine ? 0.05 : 0.10),
                lineWidth: 0.5))
    }

    // Web quote: mb-1.5, radius-control, 2pt leading border, px-2
    // py-1, micro, one line, tap jumps to the original (flash).
    private func quoteBlock(_ reply: GcReply) -> some View {
        Button { onJump(reply.id) } label: {
            Text("\(reply.senderName)：\(reply.content)")
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 12))
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(mine ? Color.daisyBlue.opacity(0.6)
                              : Color.primary.opacity(0.25))
                        .frame(width: 2)
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .padding(.bottom, 6)
    }

    /// Daisy renders Markdown (web MarkdownText); peers get plain text
    /// with @mentions accent semibold (own: underlined, inherited).
    private var messageText: some View {
        Text(attributedText)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var attributedText: AttributedString {
        let raw = message.displayText
        if isDaisy,
           let md = try? AttributedString(
               markdown: raw,
               options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            return md
        }
        guard let regex = try? NSRegularExpression(pattern: #"@[\w.-]+"#) else {
            return AttributedString(raw)
        }
        var result = AttributedString()
        var cursor = raw.startIndex
        let ns = raw as NSString
        for match in regex.matches(
            in: raw, range: NSRange(location: 0, length: ns.length))
        where match.range.length > 1 {
            guard let range = Range(match.range, in: raw) else { continue }
            result += AttributedString(String(raw[cursor..<range.lowerBound]))
            var mention = AttributedString(String(raw[range]))
            if mine {
                mention.underlineStyle = .single
            } else {
                mention.foregroundColor = .daisyBlue
                mention.font = .system(size: 14, weight: .semibold)
            }
            result += mention
            cursor = range.upperBound
        }
        result += AttributedString(String(raw[cursor...]))
        return result
    }

    // Web reactions: mt-1 gap-1 px-1, pill border px-2 py-0.5 micro;
    // mine accent border + accent 10% fill, else card + border 70%.
    @ViewBuilder
    private var reactionsRow: some View {
        if let reactions = message.reactions, !reactions.isEmpty {
            HStack(spacing: 4) {
                ForEach(reactions, id: \.emoji) { reaction in
                    let mineReacted = reaction.users.contains(myId)
                    Button { onReact(reaction.emoji) } label: {
                        Text("\(reaction.emoji) \(reaction.count)")
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(
                                mineReacted
                                    ? Color.daisyBlue.opacity(0.10)
                                    : Color(.systemBackground),
                                in: Capsule())
                            .overlay(
                                Capsule().stroke(
                                    mineReacted
                                        ? Color.daisyBlue
                                        : Color.primary.opacity(0.16),
                                    lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)
            .padding(.top, 4)
        }
    }
}

// MARK: - Search

struct SearchView: View {
    let roomId: Int
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [GcMessage] = []
    @State private var searched = false

    var body: some View {
        NavigationStack {
            List(results) { message in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(message.senderName)
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                        Text(Self.clock(message.createdAt))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    Text(message.displayText)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .overlay {
                if searched && results.isEmpty {
                    Text("没有匹配的消息").foregroundStyle(.secondary)
                }
            }
            .navigationTitle("搜索消息")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "搜索本群消息")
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

    static func clock(_ epoch: Double) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: Date(timeIntervalSince1970: epoch))
    }
}

// MARK: - Group management

struct RoomManageView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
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
    private var isGroup: Bool { room.kind == "group" }

    var body: some View {
        NavigationStack {
            Form {
                if isGroup && isOwner {
                    Section("群信息") {
                        TextField("群名", text: $editTitle)
                        Button("保存群名") {
                            Task {
                                try? await APIClient.shared.rename(roomId: room.id, title: editTitle)
                                title = editTitle
                                await state.refreshRooms()
                            }
                        }.disabled(editTitle.isEmpty || editTitle == title)
                        TextField("写一条群公告", text: $editAnnouncement, axis: .vertical)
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
                }
                if isGroup {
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
                        Text("7 天内有效，最多可用 10 次")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
                Section("成员（\(room.members.count)）") {
                    ForEach(room.members) { member in
                        HStack(spacing: 10) {
                            ZStack(alignment: .bottomTrailing) {
                                GcAvatar(name: member.displayName, member: member, size: 28)
                                Circle()
                                    .fill(member.online == true || member.id == state.me?.id
                                          ? Color.green : Color.secondary.opacity(0.4))
                                    .frame(width: 10, height: 10)
                                    .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 2))
                                    .offset(x: 2, y: 2)
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(member.id == state.me?.id
                                     ? "\(member.displayName)（你）" : member.displayName)
                                    .font(.system(size: 12, weight: .medium))
                                Text("@\(member.username)")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if member.role == "owner" {
                                Text("群主")
                                    .font(.system(size: 11, weight: .medium))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(Color.primary.opacity(0.07), in: Capsule())
                            }
                            if member.id != state.me?.id {
                                Menu {
                                    Button("悄悄话") { openDm(member) }
                                    if isGroup && isOwner {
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
                if isGroup {
                    Section {
                        Button("退出群聊", role: .destructive) { confirmLeave = true }
                    }
                }
            }
            .navigationTitle(isGroup ? "群设置" : title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .confirmationDialog("确定退出这个群？", isPresented: $confirmLeave) {
                Button("退出群聊", role: .destructive) {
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
