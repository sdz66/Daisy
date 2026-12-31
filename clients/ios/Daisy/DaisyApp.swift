import SwiftUI
import UserNotifications

@main
struct DaisyApp: App {
    @UIApplicationDelegateAdaptor(PushAppDelegate.self) private var appDelegate
    @StateObject private var state = AppState()
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(state)
                .tint(.daisyBlue)
                .task { await state.bootstrap() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        if state.loading {
            VStack(spacing: 16) {
                DaisyMark(size: 72)
                ProgressView()
            }
        } else if state.me == nil {
            LoginView()
        } else {
            MainTabView()
        }
    }
}

/// Drawn daisy mark: blue petals, yellow core. No text-as-icon.
struct DaisyMark: View {
    var size: CGFloat = 44
    var body: some View {
        ZStack {
            ForEach(0..<8, id: \.self) { i in
                Ellipse()
                    .fill(Color.daisyBlue.opacity(i % 2 == 0 ? 1 : 0.72))
                    .frame(width: size * 0.24, height: size * 0.38)
                    .offset(y: -size * 0.26)
                    .rotationEffect(.degrees(Double(i) * 45))
            }
            Circle().fill(Color.daisyYellow)
                .frame(width: size * 0.3, height: size * 0.3)
                .overlay(Circle().stroke(.white, lineWidth: size * 0.03))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Push reservation: registers for APNs only after the user opts in
/// from Settings; the device token is kept for the future backend hookup.
final class PushAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }
    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        UserDefaults.standard.set(hex, forKey: "daisy.apnsToken")
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        [.banner, .sound, .badge]
    }
}

/// Liquid Glass on iOS 26+, system material fallback on earlier systems.
/// Glass is reserved for the navigation/control layer, never content cards.
struct GlassBarModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(Color.primary.opacity(0.12), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.12), radius: 16, y: 6)
        }
    }
}

extension View {
    func glassBar() -> some View { modifier(GlassBarModifier()) }
    /// HIG minimum 44x44pt hit target for icon-only controls.
    func iconHitTarget() -> some View {
        frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
    }
}
