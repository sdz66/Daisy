import SwiftUI
import PhotosUI
import UserNotifications

// 1:1 with the original settings pages: SettingsSectionTitle (13pt
// semibold, foreground/85, inset 16, 20pt below), SettingsGroup glass
// card (GlassCard hybrid tinted, rounded-panel 22), SettingsRow
// (min-height 60, padding 12/16, control-label 14 medium, control at
// the trailing edge). Profile copy from groupchat i18n (更换头像 /
// 显示名 / 已保存 / profileHint). Tokens: webui styles/tokens.css.

private enum SettingsPalette {
    static func color(_ scheme: ColorScheme, light: (Double, Double, Double),
                      dark: (Double, Double, Double)) -> Color {
        let c = scheme == .dark ? dark : light
        return Color(red: c.0, green: c.1, blue: c.2)
    }
    static func canvas(_ s: ColorScheme) -> Color {     // --settings-canvas
        color(s, light: (0.984, 0.981, 0.976), dark: (0.122, 0.122, 0.122))
    }
    static func surface(_ s: ColorScheme) -> Color {    // --settings-surface
        color(s, light: (1, 1, 1), dark: (0.157, 0.157, 0.157))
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
    static func destructive(_ s: ColorScheme) -> Color {
        color(s, light: (0.726, 0.110, 0.110), dark: (0.988, 0.648, 0.648))
    }
}

/// SettingsGroup: liquid-glass card on iOS 26+, frosted material with
/// the web fallback's inset border + soft shadow before that.
private struct SettingsGlassCard<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)  // rounded-panel
        Group {
            if #available(iOS 26.0, *) {
                content.glassEffect(.regular, in: shape)
            } else {
                content
                    .background(.ultraThinMaterial, in: shape)
                    .overlay(shape.stroke(SettingsPalette.border(scheme).opacity(0.68), lineWidth: 1))
                    .shadow(color: .black.opacity(scheme == .dark ? 0.24 : 0.035),
                            radius: 3, y: 1)
            }
        }
        .clipShape(shape)
    }
}

private struct SectionTitle: View {
    let title: String
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))  // text-ui-heading
            .tracking(-0.13)
            .foregroundStyle(SettingsPalette.foreground(scheme).opacity(0.85))
            .padding(.horizontal, 16)                    // --settings-inset
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SettingsView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.colorScheme) private var scheme
    @AppStorage("daisy.serverURL") private var serverURL = "https://daisy-shan.duckdns.org"
    @State private var displayName = ""
    @State private var avatar: UIImage?
    @State private var photo: PhotosPickerItem?
    @State private var confirmLogout = false
    @State private var saved = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {  // --settings-module-gap
                    SectionTitle(title: "设置")
                        .padding(.bottom, -8)
                    profileSection
                    serverSection
                    notificationSection
                    logoutSection
                }
                .padding(.horizontal, 16)  // --settings-margin
                .padding(.vertical, 16)
            }
            .background(SettingsPalette.canvas(scheme))
            .toolbar(.hidden, for: .navigationBar)
            .confirmationDialog("确定退出登录？", isPresented: $confirmLogout, titleVisibility: .visible) {
                Button("退出登录", role: .destructive) { Task { await state.signOut() } }
                Button("取消", role: .cancel) {}
            }
            .onAppear {
                displayName = state.me?.displayName ?? ""
                Task {
                    if let id = state.me?.id, state.me?.hasAvatar == true,
                       let data = await APIClient.shared.avatarData(userId: id) {
                        avatar = UIImage(data: data)
                    }
                }
            }
            .onChange(of: photo) { item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data),
                       let png = image.pngData(),
                       let user = try? await APIClient.shared.uploadAvatar(png) {
                        avatar = image
                        state.me = user
                    }
                    photo = nil
                }
            }
            .onChange(of: displayName) { _ in saved = false }
        }
    }

    // MARK: - Sections (title 20pt above its glass card)

    private var profileSection: some View {
        VStack(alignment: .leading, spacing: 20) {
            SectionTitle(title: "个人资料")
            SettingsGlassCard {
                VStack(spacing: 0) {
                    row {
                        HStack(spacing: 12) {
                            avatarView
                            VStack(alignment: .leading, spacing: 0) {
                                Text(state.me?.displayName ?? "")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(SettingsPalette.foreground(scheme))
                                    .lineLimit(1)
                                Text("@\(state.me?.username ?? "")")
                                    .font(.system(size: 11, weight: .medium))  // ui-micro
                                    .foregroundStyle(SettingsPalette.muted(scheme))
                                    .lineLimit(1)
                            }
                        }
                    } control: {
                        PhotosPicker(selection: $photo, matching: .images) {
                            Text("更换头像")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(SettingsPalette.foreground(scheme))
                                .padding(.horizontal, 12)
                                .frame(height: 36)  // button sm h-9 px-3
                                .background(.ultraThinMaterial,
                                            in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12)
                                    .stroke(SettingsPalette.border(scheme), lineWidth: 1))
                        }
                    }
                    row(title: "显示名") {
                        pillField("显示名", text: $displayName)
                            .frame(width: 168)
                    }
                    row(title: "会显示在群聊消息和成员列表里。", titleIsCaption: true) {
                        Button(saved ? "已保存" : "保存") {
                            Task {
                                if let user = try? await APIClient.shared
                                    .updateProfile(displayName: displayName) {
                                    state.me = user
                                    saved = true
                                }
                            }
                        }
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(SettingsPalette.foreground(scheme))
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12)
                            .stroke(SettingsPalette.border(scheme), lineWidth: 1))
                        .disabled(displayName.isEmpty || displayName == state.me?.displayName)
                        .opacity(displayName.isEmpty || displayName == state.me?.displayName ? 0.5 : 1)
                    }
                }
            }
        }
    }

    private var serverSection: some View {
        VStack(alignment: .leading, spacing: 20) {
            SectionTitle(title: "服务器")
            SettingsGlassCard {
                VStack(spacing: 0) {
                    row(title: "后端地址") {
                        pillField("后端地址", text: $serverURL)
                            .autocapitalization(.none)
                            .autocorrectionDisabled()
                            .frame(width: 200)
                    }
                    captionRow("改地址后重新登录生效")
                }
            }
        }
    }

    private var notificationSection: some View {
        VStack(alignment: .leading, spacing: 20) {
            SectionTitle(title: "通知")
            SettingsGlassCard {
                VStack(spacing: 0) {
                    row(title: "推送通知") {
                        Button("开启") {
                            Task {
                                let center = UNUserNotificationCenter.current()
                                if (try? await center.requestAuthorization(
                                    options: [.alert, .sound, .badge])) == true {
                                    await MainActor.run {
                                        UIApplication.shared.registerForRemoteNotifications()
                                    }
                                }
                            }
                        }
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(SettingsPalette.foreground(scheme))
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12)
                            .stroke(SettingsPalette.border(scheme), lineWidth: 1))
                    }
                    captionRow("后端推送接入后，新消息会通过 APNs 提醒。")
                }
            }
        }
    }

    private var logoutSection: some View {
        SettingsGlassCard {
            Button { confirmLogout = true } label: {
                Text("退出登录")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(SettingsPalette.destructive(scheme))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .frame(minHeight: 60)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Row primitives (SettingsRow: min-h-60, padding 12/16)

    private func row<Control: View>(title: String, titleIsCaption: Bool = false,
                                    @ViewBuilder control: () -> Control) -> some View {
        row {
            Text(title)
                .font(titleIsCaption ? .system(size: 12) : .system(size: 14, weight: .medium))
                .foregroundStyle(titleIsCaption
                    ? SettingsPalette.muted(scheme) : SettingsPalette.foreground(scheme))
        } control: { control() }
    }

    private func row<Leading: View, Control: View>(
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(spacing: 16) {
            leading()
                .frame(maxWidth: .infinity, alignment: .leading)
            control()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 60)
    }

    private func captionRow(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))  // text-caption
            .foregroundStyle(SettingsPalette.muted(scheme))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
    }

    /// Settings inputs: h-9 pill, text-ui 13, bordered surface.
    private func pillField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .font(.system(size: 13))
            .foregroundStyle(SettingsPalette.foreground(scheme))
            .multilineTextAlignment(.trailing)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(SettingsPalette.surface(scheme), in: Capsule())
            .overlay(Capsule().stroke(SettingsPalette.border(scheme), lineWidth: 1))
    }

    /// Avatar lg (44): photo, else white silhouette on member color/accent.
    private var avatarView: some View {
        ZStack {
            Circle().fill(avatarBackground)
            if let avatar {
                Image(uiImage: avatar).resizable().scaledToFill()
            } else {
                SettingsSilhouette()
                    .fill(.white.opacity(0.92))
                    .frame(width: 44 * 0.72, height: 44 * 0.72)
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    private var avatarBackground: Color {
        if let hex = state.me?.color, let parsed = Color(settingsHex: hex) { return parsed }
        return scheme == .dark ? Color.daisySky : Color.daisyBlue
    }
}

/// The web avatar glyph: head circle + shoulders, drawn.
private struct SettingsSilhouette: Shape {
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
    init?(settingsHex: String) {
        var hex = settingsHex.trimmingCharacters(in: .whitespaces)
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6, let value = UInt64(hex, radix: 16) else { return nil }
        self.init(red: Double((value >> 16) & 0xFF) / 255,
                  green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }
}
