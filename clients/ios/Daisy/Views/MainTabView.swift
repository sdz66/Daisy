import SwiftUI

/// Four-entry navigation replicating the web `MobileBottomNav`
/// (webui/src/App.tsx): icon only (labels are accessibility-only),
/// floating frosted-glass pill, selected entry on an accent-15% capsule,
/// group unread badge hidden while the groups tab is active.
struct MainTabView: View {
    @EnvironmentObject var state: AppState
    @AppStorage("daisy.serverURL") private var serverURL = "https://daisy-shan.duckdns.org"
    @State private var tab = 0
    @State private var notice: String?
    @Namespace private var navPill
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch tab {
                case 0:
                    if let room = state.privateRoom {
                        RoomView(room: room, isHome: true)
                    } else {
                        homeFallback
                    }
                case 1: GroupsView()
                case 2: ToolsView()
                default: SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Reserve the bar's height like the web flex column does:
            // pt-1.5 + py-1 + item (py-1.5 + 36pt pill) + pb-2 = 70pt.
            .padding(.bottom, 70)

            bottomNav
        }
        .background(DaisyDS.background)
    }

    /// Private room not loaded yet: the web MobileWelcome landing,
    /// with the server as the workspace card. Suggestions retry the
    /// connection, since there is no room to send them to yet.
    private var homeFallback: some View {
        ScrollView {
            VStack(spacing: 16) {
                MobileWelcomeView(
                    workspaceName: URL(string: serverURL)?.host ?? serverURL,
                    workspacePath: serverURL,
                    onSuggestion: { _ in
                        notice = "私聊房间还没连上，正在重试…"
                        Task {
                            await state.refreshRooms()
                            if state.privateRoom == nil {
                                notice = state.errorMessage ?? "还没连上私聊房间，稍后再试"
                            }
                        }
                    })
                if let notice {
                    Text(notice).font(DaisyType.ui).foregroundStyle(DaisyDS.mutedForeground)
                }
                Button("刷新") { Task { await state.refreshRooms() } }
                    .font(DaisyType.uiMedium)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 48)
            .padding(.bottom, 24)
        }
    }

    private var bottomNav: some View {
        HStack(spacing: 0) {
            tabButton(0, label: "私聊", badge: 0)
            tabButton(1, label: "群聊", badge: tab == 1 ? 0 : state.groupUnread)
            tabButton(2, label: "工具技能", badge: 0)
            tabButton(3, label: "设置", badge: 0)
        }
        .padding(.horizontal, 6)   // web px-1.5
        .padding(.vertical, 4)     // web py-1
        .daisyGlass(cornerRadius: DaisyDS.Radius.pill, interactive: true)
        .padding(.horizontal, 12)  // web px-3
        .padding(.top, 6)          // web pt-1.5
        .padding(.bottom, 8)       // web pb-[max(0.5rem, safe-area)]
        .ignoresSafeArea(.container, edges: .bottom)
        .accessibilityElement(children: .contain)
    }

    private func tabButton(_ index: Int, label: String, badge: Int) -> some View {
        let active = tab == index
        return Button {
            if reduceMotion { tab = index }
            else { withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { tab = index } }
        } label: {
            ZStack(alignment: .top) {
                // Selected capsule: web rounded-full px-4 py-1 bg-accent/15
                // around a 28pt icon (60x36), sliding between entries.
                ZStack {
                    if active {
                        Capsule()
                            .fill(DaisyDS.accent.opacity(0.15))
                            .matchedGeometryEffect(id: "navPill", in: navPill)
                    }
                    icon(index, active: active)
                }
                .frame(width: 60, height: 36)
                .frame(maxWidth: .infinity, minHeight: 48) // web py-1.5 around the pill
                .contentShape(Rectangle())

                if badge > 0 {
                    // web: h-4 min-w-4 px-1, 10pt semibold, accent fill,
                    // end-[calc(50%-1.4rem)] top-1
                    Text(badge > 99 ? "99+" : "\(badge)")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .frame(minWidth: 16, minHeight: 16)
                        .background(DaisyDS.accent, in: Capsule())
                        .offset(x: 22, y: 4)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(badge > 0 ? "\(label)，\(badge) 条未读" : label)
        .accessibilityAddTraits(active ? [.isSelected] : [])
    }

    @ViewBuilder
    private func icon(_ index: Int, active: Bool) -> some View {
        // Web: active text-accent, inactive foreground/55.
        let color = active ? DaisyDS.accent : DaisyDS.foreground.opacity(0.55)
        switch index {
        case 0: DaisyMark(size: 28, petalColor: color)
        case 1: DaisyNavIcon(kind: .groups, size: 28).foregroundStyle(color)
        case 2: DaisyNavIcon(kind: .tools, size: 28).foregroundStyle(color)
        default: DaisyNavIcon(kind: .settings, size: 28).foregroundStyle(color)
        }
    }
}

/// Narrow-screen landing mirroring `webui/src/components/thread/MobileWelcome.tsx`:
/// glass logo card, greeting, workspace card and suggestion buttons over
/// the three colour discs. Strings are the zh-CN `mobileHome` locale.
struct MobileWelcomeView: View {
    var workspaceName: String
    var workspacePath: String
    var fullAccess = false
    var onSuggestion: (String) -> Void
    @Environment(\.colorScheme) private var scheme
    /// Web badge/tile fill: white/55 light, white/10 dark; ring black/6, white/10.
    private var tileFill: Color { scheme == .dark ? .white.opacity(0.1) : .white.opacity(0.55) }
    private var tileRing: Color { scheme == .dark ? .white.opacity(0.1) : .black.opacity(0.06) }

    private struct Suggestion: Identifiable {
        var id: String
        var icon: String
        var label: String
    }
    private let suggestions = [
        Suggestion(id: "files", icon: "folder", label: "查看工作区文件"),
        Suggestion(id: "project", icon: "sparkles", label: "新建一个项目"),
        Suggestion(id: "script", icon: "terminal.fill", label: "写一个脚本"),
    ]

    var body: some View {
        VStack(spacing: 20) { // web gap-5, max-w-[22rem] px-1
            VStack(spacing: 12) { // web gap-3
                DaisyMark(size: 36) // web h-9 w-9 in a 64pt card, rounded-[1.25rem]
                    .frame(width: 64, height: 64)
                    .daisyGlass(cornerRadius: DaisyDS.Radius.logoCard)
                VStack(spacing: 4) { // web space-y-1
                    Text("今天想完成什么？")
                        .font(DaisyType.greeting) // 22 semibold, leading-7
                        .tracking(-0.22)
                        .foregroundStyle(DaisyDS.foreground)
                        .multilineTextAlignment(.center)
                    Text("daisy 会在工作区里创建项目、写脚本")
                        .font(DaisyType.ui)
                        .foregroundStyle(DaisyDS.mutedForeground)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 304) // web max-w-[19rem]
                }
            }

            workspaceCard

            VStack(spacing: 8) { // web gap-2
                ForEach(suggestions) { suggestion in
                    Button { onSuggestion(suggestion.label) } label: {
                        HStack(spacing: 12) { // web gap-3 px-4 py-3 min-h-12
                            Image(systemName: suggestion.icon)
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(DaisyDS.accent)
                                .frame(width: 16, height: 16)
                            Text(suggestion.label)
                                .font(DaisyType.uiMedium)
                                .foregroundStyle(DaisyDS.foreground)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(minHeight: 48)
                        .contentShape(RoundedRectangle(
                            cornerRadius: DaisyDS.Radius.floating, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .daisyGlass(cornerRadius: DaisyDS.Radius.floating, interactive: true)
                }
            }
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: 352)
        .background(DaisyWelcomeBackdrop().padding(.horizontal, -8))
    }

    private var workspaceCard: some View {
        VStack(alignment: .leading, spacing: 10) { // web mt-2.5 below the header row
            HStack(spacing: 8) {
                Text("当前工作区")
                    .font(DaisyType.uiMicro)
                    .tracking(0.4)
                    .foregroundStyle(DaisyDS.mutedForeground)
                Spacer(minLength: 0)
                HStack(spacing: 4) { // access badge: rounded-full px-2 py-0.5 ring-1
                    Image(systemName: fullAccess ? "lock.open" : "lock")
                        .font(.system(size: 10, weight: .medium))
                    Text(fullAccess ? "完全访问" : "仅限当前目录")
                        .font(DaisyType.uiMicro)
                }
                .foregroundStyle(fullAccess ? DaisyDS.foreground.opacity(0.75)
                                            : DaisyDS.mutedForeground)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(tileFill, in: Capsule())
                .overlay(Capsule().stroke(tileRing, lineWidth: 0.5))
            }
            HStack(spacing: 10) { // web gap-2.5
                Image(systemName: "folder")
                    .font(.system(size: 16))
                    .foregroundStyle(DaisyDS.mutedForeground)
                    .frame(width: 36, height: 36) // web h-9 w-9 rounded-control
                    .background(tileFill, in: RoundedRectangle(
                        cornerRadius: DaisyDS.Radius.control, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: DaisyDS.Radius.control,
                                              style: .continuous)
                        .stroke(tileRing, lineWidth: 0.5))
                VStack(alignment: .leading, spacing: 0) {
                    Text(workspaceName)
                        .font(DaisyType.workspaceName) // 15 medium, leading-5
                        .foregroundStyle(DaisyDS.foreground)
                        .lineLimit(1)
                    Text(workspacePath)
                        .font(DaisyType.uiMicro) // leading-4
                        .foregroundStyle(DaisyDS.mutedForeground.opacity(0.85))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 16) // web px-4 py-3.5 rounded-[1.375rem]
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .daisyGlass(cornerRadius: DaisyDS.Radius.panel)
    }
}
