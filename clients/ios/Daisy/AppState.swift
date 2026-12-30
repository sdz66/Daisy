import Foundation
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    @Published var me: GcUser?
    @Published var rooms: [GcRoom] = []
    @Published var loading = true
    @Published var errorMessage: String?
    private var eventTask: Task<Void, Never>?

    var privateRoom: GcRoom? { rooms.first { $0.isPrivateAgent } }
    var groupRooms: [GcRoom] { rooms.filter { !$0.isPrivateAgent } }
    var groupUnread: Int { groupRooms.reduce(0) { $0 + $1.unread } }

    func bootstrap() async {
        loading = true
        defer { loading = false }
        guard APIClient.shared.token != nil else { return }
        do {
            me = try await APIClient.shared.me()
            if me != nil { await refreshRooms(); startEvents() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func refreshRooms() async {
        do { rooms = try await APIClient.shared.rooms() }
        catch { errorMessage = error.localizedDescription }
    }

    func startEvents() {
        eventTask?.cancel()
        eventTask = Task {
            await APIClient.shared.streamEvents { [weak self] _ in
                Task { @MainActor in await self?.refreshRooms() }
            }
        }
    }

    func signedIn(_ user: GcUser) async {
        me = user
        await refreshRooms()
        startEvents()
    }

    func signOut() async {
        eventTask?.cancel()
        await APIClient.shared.logout()
        me = nil
        rooms = []
    }
}

extension Color {
    static let daisyBlue = Color(red: 0x1A / 255, green: 0x5F / 255, blue: 0xAF / 255)
    static let daisySky = Color(red: 0x57 / 255, green: 0xB3 / 255, blue: 0xEE / 255)
    static let daisyYellow = Color(red: 0xF5 / 255, green: 0xC2 / 255, blue: 0x2F / 255)
}
