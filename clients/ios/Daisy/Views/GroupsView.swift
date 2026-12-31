import SwiftUI

// 1:1 with webui GroupChatView.tsx room-list aside + shared.tsx Avatar:
// header (me avatar sm, title, name @username, logout), three outline
// actions, search field, then room rows (avatar md, title/time baseline,
// preview + unread badge). Tokens from webui styles/tokens.css and
// tailwind.config.js font sizes; accent #1A5FAF (dark: #57B3EE).

private enum GroupsPalette {
    static func color(_ scheme: ColorScheme, light: (Double, Double, Double),
                      dark: (Double, Double, Double)) -> Color {
        let c = scheme == .dark ? dark : light
        return Color(red: c.0, green: c.1, blue: c.2)
    }
    static func sidebar(_ s: ColorScheme) -> Color {   // --sidebar
        color(s, light: (0.965, 0.960, 0.951), dark: (0.106, 0.106, 0.106))
    }
    static func foreground(_ s: ColorScheme) -> Color { // --foreground
        color(s, light: (0.144, 0.144, 0.156), dark: (0.875, 0.875, 0.875))
    }
    static func muted(_ s: ColorScheme) -> Color {      // --muted-foreground
        color(s, light: (0.384, 0.384, 0.416), dark: (0.674, 0.674, 0.674))
    }
    static func border(_ s: ColorScheme) -> Color {     // --border
        color(s, light: (0.856, 0.844, 0.824), dark: (0.243, 0.243, 0.243))
    }
    static func accent(_ s: ColorScheme) -> Color {     // --style-accent
        s == .dark ? Color.daisySky : Color.daisyBlue
    }
    static func badgeText(_ s: ColorScheme) -> Color {  // .gc-unread-badge
        s == .dark ? Color(red: 0.055, green: 0.094, blue: 0.169) : .white
    }
    static func destructive(_ s: ColorScheme) -> Color {
        color(s, light: (0.726, 0.110, 0.110), dark: (0.988, 0.648, 0.648))
    }
}

struct GroupsView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.colorScheme) private var scheme
    @State private var filter = ""
    @State private var showCreate = false
    @State private var showJoin = false
    @State private var newTitle = ""
    @State private var joinCode = ""
    @State private var showDmPicker = false
    @State private var confirmLogout = false

    private var visibleRooms: [GcRoom] {
        let query = filter.trimmingCharacters(in: .whitespaces)
        return state.groupRooms.filter {
            query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    header
                    actions
                    searchField
                    roomList
                }
                .padding(.bottom, 8)
            }
            .background(GroupsPalette.sidebar(scheme))
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await state.refreshRooms() }
            .sheet(isPresented: $showDmPicker) { DmPickerView().environmentObject(state) }
            .confirmationDialog("确定退出登录？", isPresented: $confirmLogout, titleVisibility: .visible) {
                Button("退出登录", role: .destructive) { Task { await state.signOut() } }
                Button("取消", role: .cancel) {}
            }
            .alert("建群", isPresented: $showCreate) {
                TextField("群名", text: $newTitle)
                Button("取消", role: .cancel) {}
                Button("创建") {
                    let title = newTitle.trimmingCharacters(in: .whitespaces)
                    newTitle = ""
                    guard !title.isEmpty else { return }
                    Task {
                        _ = try? await APIClient.shared.createRoom(title: title)
                        await state.refreshRooms()
                    }
                }
            }
            .alert("邀请码加入", isPresented: $showJoin) {
                TextField("邀请码", text: $joinCode)
                Button("取消", role: .cancel) {}
                Button("加入") {
                    let code = joinCode.trimmingCharacters(in: .whitespaces)
                    joinCode = ""
                    guard !code.isEmpty else { return }
                    Task {
                        _ = try? await APIClient.shared.joinRoom(code: code)
                        await state.refreshRooms()
                    }
                }
            }
        }
    }

    // px-3 pb-2 pt-3, gap-2: avatar sm (28), heading + micro, logout icon.
    private var header: some View {
        HStack(spacing: 8) {
            RoomListAvatar(name: state.me?.displayName ?? "", colorHex: state.me?.color,
                     size: 28, userId: state.me?.id, hasAvatar: state.me?.hasAvatar == true)
            VStack(alignment: .leading, spacing: 0) {
                Text("群聊")
                    .font(.system(size: 13, weight: .semibold))  // text-ui-heading
                    .foregroundStyle(GroupsPalette.foreground(scheme))
                    .lineLimit(1)
                Text("\(state.me?.displayName ?? "") @\(state.me?.username ?? "")")
                    .font(.system(size: 11, weight: .medium))    // text-ui-micro
                    .foregroundStyle(GroupsPalette.muted(scheme))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { confirmLogout = true } label: {
                Image(systemName: "rectangle.portrait.and.arrow.right")
                    .font(.system(size: 16))
                    .foregroundStyle(GroupsPalette.muted(scheme))
                    .frame(width: 32, height: 32)                // h-8 w-8
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("退出登录")
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    // px-3 pb-2, gap-1.5: three flex-1 outline buttons, size sm (h-9 px-3).
    private var actions: some View {
        HStack(spacing: 6) {
            outlineButton("建群", icon: "plus") { showCreate = true }
            outlineButton("邀请码加入") { showJoin = true }
            outlineButton("私聊") { showDmPicker = true }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func outlineButton(_ title: String, icon: String? = nil,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 14, weight: .medium))
                }
                Text(title).font(.system(size: 14, weight: .medium))  // control-label
            }
            .foregroundStyle(GroupsPalette.foreground(scheme))
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12)
                .stroke(GroupsPalette.border(scheme), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // px-3 pb-2: h-8 input, search icon 14 at start-2.5, ps-8.
    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14))
                .foregroundStyle(GroupsPalette.muted(scheme))
            TextField("搜索聊天", text: $filter)
                .font(.system(size: 12, weight: .medium))  // text-ui-label
                .foregroundStyle(GroupsPalette.foreground(scheme))
                .autocorrectionDisabled()
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(GroupsPalette.color(scheme, light: (1, 1, 1), dark: (0.157, 0.157, 0.157)),
                    in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12)
            .stroke(GroupsPalette.border(scheme), lineWidth: 1))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    // px-2 list; rows rounded-panel (22) px-2.5 py-2.5 gap-2.5.
    @ViewBuilder
    private var roomList: some View {
        if let error = state.errorMessage, visibleRooms.isEmpty {
            VStack(spacing: 8) {
                Text(error)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(GroupsPalette.destructive(scheme))
                    .multilineTextAlignment(.center)
                Button("重试") { Task { await state.refreshRooms() } }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(GroupsPalette.foreground(scheme))
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .overlay(RoundedRectangle(cornerRadius: 12)
                        .stroke(GroupsPalette.border(scheme), lineWidth: 1))
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 8)
            .padding(.vertical, 24)
        } else if visibleRooms.isEmpty {
            Text("还没有聊天，建个群或用邀请码加入吧")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(GroupsPalette.muted(scheme))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
                .padding(.vertical, 32)
        } else {
            LazyVStack(spacing: 0) {
                ForEach(visibleRooms) { room in
                    NavigationLink {
                        RoomView(room: room)
                    } label: {
                        RoomRow(room: room, meId: state.me?.id)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
        }
    }
}

private struct RoomRow: View {
    let room: GcRoom
    let meId: Int?
    @Environment(\.colorScheme) private var scheme

    private var other: GcMember? { room.members.first { $0.id != meId } }
    private var preview: String {
        guard let msg = room.lastMsg, !msg.isEmpty else { return "" }
        if room.kind == "group", let sender = room.lastSender, !sender.isEmpty {
            return "\(sender)：\(msg)"
        }
        return msg
    }

    var body: some View {
        HStack(spacing: 10) {
            ZStack(alignment: .bottomTrailing) {
                if room.kind == "private_dm" {
                    RoomListAvatar(name: other?.displayName ?? room.title, colorHex: other?.color,
                             size: 36, userId: other?.id, hasAvatar: other?.hasAvatar == true)
                } else {
                    RoomListAvatar(name: room.title, colorHex: nil, size: 36)
                }
                if room.kind == "private_dm", other?.online == true {
                    Circle()
                        .fill(Color(red: 0.062, green: 0.718, blue: 0.499))  // emerald-500
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(GroupsPalette.sidebar(scheme), lineWidth: 2))
                        .offset(x: 2, y: 2)
                }
            }
            VStack(alignment: .leading, spacing: 2) {  // mt-0.5 between lines
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(room.title)
                        .font(.system(size: 14, weight: room.unread > 0 ? .semibold : .regular))
                        .foregroundStyle(GroupsPalette.foreground(scheme))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(formatListTime(room.lastAt))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(GroupsPalette.muted(scheme))
                }
                HStack(spacing: 8) {
                    Text(room.mentioned == true ? "[有人@你] \(preview)" : preview)
                        .font(.system(size: 12, weight: .medium))  // text-ui-label
                        .foregroundStyle(room.mentioned == true
                            ? GroupsPalette.accent(scheme) : GroupsPalette.muted(scheme))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if room.unread > 0 {
                        Text(room.unread > 99 ? "99+" : "\(room.unread)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(GroupsPalette.badgeText(scheme))
                            .padding(.horizontal, 6)
                            .frame(minWidth: 20, minHeight: 20)  // h-5 min-w-5 px-1.5
                            .background(GroupsPalette.accent(scheme), in: Capsule())
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .contentShape(RoundedRectangle(cornerRadius: 22))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(room.unread > 0 ? "\(room.title)，\(room.unread) 条未读" : room.title)
    }
}

/// shared.tsx Avatar: photo if set, else white person silhouette (72%)
/// on member color, falling back to the accent.
private struct RoomListAvatar: View {
    let name: String
    let colorHex: String?
    let size: CGFloat
    var userId: Int? = nil
    var hasAvatar: Bool = false
    @Environment(\.colorScheme) private var scheme
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Circle().fill(background)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                PersonSilhouette()
                    .fill(.white.opacity(0.92))
                    .frame(width: size * 0.72, height: size * 0.72)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
        .task(id: userId) {
            guard hasAvatar, let userId,
                  let data = await APIClient.shared.avatarData(userId: userId) else { return }
            image = UIImage(data: data)
        }
    }

    private var background: Color {
        if let colorHex, let parsed = Color(hexString: colorHex) { return parsed }
        return GroupsPalette.accent(scheme)
    }
}

/// The web avatar glyph: head circle + shoulders, drawn, not an icon font.
private struct PersonSilhouette: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width, h = rect.height
        path.addEllipse(in: CGRect(x: rect.minX + w * 0.325, y: rect.minY + h * 0.20,
                                   width: w * 0.35, height: h * 0.35))
        path.move(to: CGPoint(x: rect.minX + w * 0.146, y: rect.minY + h * 0.875))
        path.addCurve(to: CGPoint(x: rect.minX + w * 0.5, y: rect.minY + h * 0.638),
                      control1: CGPoint(x: rect.minX + w * 0.196, y: rect.minY + h * 0.717),
                      control2: CGPoint(x: rect.minX + w * 0.33, y: rect.minY + h * 0.638))
        path.addCurve(to: CGPoint(x: rect.minX + w * 0.854, y: rect.minY + h * 0.875),
                      control1: CGPoint(x: rect.minX + w * 0.67, y: rect.minY + h * 0.638),
                      control2: CGPoint(x: rect.minX + w * 0.804, y: rect.minY + h * 0.717))
        path.closeSubpath()
        return path
    }
}

private extension Color {
    init?(hexString: String) {
        var hex = hexString.trimmingCharacters(in: .whitespaces)
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6, let value = UInt64(hex, radix: 16) else { return nil }
        self.init(red: Double((value >> 16) & 0xFF) / 255,
                  green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }
}

/// shared.tsx formatListTime: today HH:mm, yesterday, weekday <7d, else M/d.
private func formatListTime(_ epochSeconds: Double?) -> String {
    guard let epochSeconds, epochSeconds > 0 else { return "" }
    let date = Date(timeIntervalSince1970: epochSeconds)
    let calendar = Calendar.current
    let days = calendar.dateComponents([.day],
        from: calendar.startOfDay(for: date),
        to: calendar.startOfDay(for: Date())).day ?? 0
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "zh_CN")
    switch days {
    case 0: formatter.dateFormat = "HH:mm"
    case 1: return "昨天"
    case 2..<7: formatter.dateFormat = "EEE"
    default: formatter.dateFormat = "M/d"
    }
    return formatter.string(from: date)
}

// DmDialog: search users, rows rounded-control px-2.5 py-2 gap-2.5,
// avatar sm (28), name ui-body, @username ui-micro muted.
struct DmPickerView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var users: [GcUser]? = nil
    @State private var query = ""
    @State private var error: String?
    @State private var dmRoom: GcRoom?

    private var visible: [GcUser] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return (users ?? []).filter {
            q.isEmpty
                || $0.displayName.localizedCaseInsensitiveContains(q)
                || $0.username.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("搜索用户", text: $query)
                        .font(.system(size: 13))
                        .foregroundStyle(GroupsPalette.foreground(scheme))
                        .autocorrectionDisabled()
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background(GroupsPalette.color(scheme, light: (1, 1, 1),
                                                         dark: (0.157, 0.157, 0.157)),
                                    in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12)
                            .stroke(GroupsPalette.border(scheme), lineWidth: 1))
                    if let error {
                        Text(error)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(GroupsPalette.destructive(scheme))
                    }
                    if users != nil && visible.isEmpty {
                        Text("还没有可私聊的人，先加入一个群，群成员会显示在这里")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(GroupsPalette.muted(scheme))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    }
                    LazyVStack(spacing: 0) {
                        ForEach(visible) { user in
                            Button {
                                Task {
                                    guard let roomId = try? await APIClient.shared
                                        .openDm(userId: user.id) else {
                                        error = "加载失败，请检查网络后重试"
                                        return
                                    }
                                    await state.refreshRooms()
                                    dmRoom = state.rooms.first { $0.id == roomId }
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    RoomListAvatar(name: user.displayName, colorHex: user.color,
                                             size: 28, userId: user.id,
                                             hasAvatar: user.hasAvatar == true)
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(user.displayName)
                                            .font(.system(size: 14))
                                            .foregroundStyle(GroupsPalette.foreground(scheme))
                                            .lineLimit(1)
                                        Text("@\(user.username)")
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(GroupsPalette.muted(scheme))
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .contentShape(RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(16)
            }
            .background(GroupsPalette.sidebar(scheme))
            .navigationTitle("私聊")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } }
            }
            .sheet(item: $dmRoom) { room in
                NavigationStack { RoomView(room: room) }.environmentObject(state)
            }
            .task {
                do {
                    users = try await APIClient.shared.users()
                        .filter { $0.id != state.me?.id }
                } catch {
                    users = []
                    self.error = "加载失败，请检查网络后重试"
                }
            }
        }
    }
}
