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
                .tint(DaisyDS.accent)
                .task { await state.bootstrap() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        ZStack {
            DaisyDS.background.ignoresSafeArea()
            if state.loading {
                // Same glass logo card as the web MobileWelcome header.
                VStack(spacing: 20) {
                    DaisyMark(size: 36)
                        .frame(width: 64, height: 64)
                        .daisyGlass(cornerRadius: DaisyDS.Radius.logoCard)
                    ProgressView()
                }
            } else if state.me == nil {
                LoginView()
            } else {
                MainTabView()
            }
        }
    }
}

/// Drawn daisy mark matching `webui/public/brand/daisy_mark.svg`:
/// eight petals in the brand radial gradient, yellow-gradient core.
/// Pass `petalColor` for the monochrome nav-icon variant
/// (`webui/src/icons/nav.tsx` NavPrivateIcon: currentColor petals,
/// alternating 1 / 0.72 opacity, yellow core with white ring).
struct DaisyMark: View {
    var size: CGFloat = 44
    var petalColor: Color? = nil
    var body: some View {
        ZStack {
            ForEach(0..<8, id: \.self) { i in
                petal(opacity: i % 2 == 0 ? 1 : 0.72)
                    .frame(width: size * 0.225, height: size * 0.342)
                    .offset(y: -size * 0.233)
                    .rotationEffect(.degrees(Double(i) * 45))
            }
            Circle()
                .fill(DaisyDS.coreGradient)
                .frame(width: size * 0.328, height: size * 0.328)
                .overlay(Circle().stroke(.white, lineWidth: max(1, size * 0.046)))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func petal(opacity: Double) -> some View {
        if let petalColor {
            Ellipse().fill(petalColor.opacity(opacity))
        } else {
            Ellipse().fill(DaisyDS.petalGradient).opacity(opacity == 1 ? 1 : 0.9)
        }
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

extension View {
    /// Floating glass pill bar (kept for existing call sites; see DesignSystem).
    func glassBar() -> some View {
        daisyGlass(cornerRadius: DaisyDS.Radius.pill, interactive: true)
    }
    /// HIG minimum 44x44pt hit target for icon-only controls.
    func iconHitTarget() -> some View {
        frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
    }
}
