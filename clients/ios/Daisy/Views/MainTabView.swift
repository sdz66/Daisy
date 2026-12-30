import SwiftUI

/// Four-entry navigation, icon only (labels are accessibility-only),
/// floating glass pill bar using native materials.
struct MainTabView: View {
    @EnvironmentObject var state: AppState
    @State private var tab = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch tab {
                case 0:
                    if let room = state.privateRoom {
                        RoomView(room: room, isHome: true)
                    } else {
                        VStack(spacing: 16) {
                            DaisyMark(size: 72)
                            Text("你好，\(state.me?.displayName ?? "")")
                                .font(.title2.bold())
                            Text("今天想聊些什么？").foregroundStyle(.secondary)
                            Button("刷新") { Task { await state.refreshRooms() } }
                        }
                    }
                case 1: GroupsView()
                case 2: ToolsView()
                default: SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, 64)

            HStack {
                tabButton(0, icon: "flower", label: "私聊")
                tabButton(1, icon: "bubble.left.and.bubble.right.fill", label: "群聊",
                          badge: state.groupUnread)
                tabButton(2, icon: "wrench.and.screwdriver.fill", label: "工具技能")
                tabButton(3, icon: "gearshape.fill", label: "设置")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.35), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.12), radius: 16, y: 6)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }

    private func tabButton(_ index: Int, icon: String, label: String, badge: Int = 0) -> some View {
        Button { tab = index } label: {
            ZStack(alignment: .topTrailing) {
                Group {
                    if index == 0 {
                        DaisyMark(size: 28)
                            .saturation(tab == index ? 1 : 0.25)
                            .opacity(tab == index ? 1 : 0.55)
                    } else {
                        Image(systemName: icon)
                            .font(.system(size: 24))
                            .foregroundStyle(tab == index ? Color.daisyBlue : Color.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(tab == index ? Color.daisyBlue.opacity(0.14) : .clear, in: Capsule())
                if badge > 0 {
                    Text(badge > 99 ? "99+" : "\(badge)")
                        .font(.caption2.bold()).foregroundStyle(.white)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Color.daisyBlue, in: Capsule())
                        .offset(x: -18, y: -2)
                }
            }
        }
        .accessibilityLabel(label)
    }
}
