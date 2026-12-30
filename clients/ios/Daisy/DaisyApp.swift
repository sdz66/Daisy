import SwiftUI

@main
struct DaisyApp: App {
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
    }
}
