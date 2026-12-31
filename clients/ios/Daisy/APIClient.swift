import Foundation
import Security

enum APIError: LocalizedError {
    case http(Int, String)
    case badURL
    var errorDescription: String? {
        switch self {
        case .http(let code, let message): return message.isEmpty ? "HTTP \(code)" : message
        case .badURL: return "服务器地址不正确"
        }
    }
}

/// Talks to the existing daisy backend: groupchat API under /gc-api,
/// Bearer token auth, SSE for realtime events. No backend changes needed.
final class APIClient {
    static let shared = APIClient()
    private init() {}

    var baseURL: URL {
        let raw = UserDefaults.standard.string(forKey: "daisy.serverURL")
            ?? "https://daisy-shan.duckdns.org"
        return URL(string: raw.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")))
            ?? URL(string: "https://daisy-shan.duckdns.org")!
    }
    /// Bearer token lives in the Keychain, never UserDefaults.
    var token: String? {
        get { KeychainStore.read() }
        set { KeychainStore.write(newValue) }
    }

    private func request<T: Decodable>(_ path: String, method: String = "GET",
                                       body: [String: Any]? = nil) async throws -> T {
        var req = URLRequest(url: baseURL.appendingPathComponent("gc-api" + path))
        req.httpMethod = method
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String ?? ""
            if code == 401 { token = nil }
            throw APIError.http(code, message)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private struct AuthResponse: Decodable { var user: GcUser; var token: String? }
    private struct RoomsResponse: Decodable { var rooms: [GcRoom] }
    private struct MessagesResponse: Decodable { var messages: [GcMessage] }
    private struct SendResponse: Decodable { var message: GcMessage }
    private struct UserResponse: Decodable { var user: GcUser? }
    private struct RoomIdResponse: Decodable { var room_id: Int }
    private struct UsersResponse: Decodable { var users: [GcUser] }
    private struct InviteResponse: Decodable { var code: String; var expires_in_days: Int? }
    struct OkResponse: Decodable { var ok: Bool? }

    func login(username: String, password: String) async throws -> GcUser {
        let data: AuthResponse = try await request("/api/login", method: "POST",
            body: ["username": username, "password": password])
        token = data.token
        return data.user
    }
    func register(username: String, password: String, displayName: String) async throws -> GcUser {
        let data: AuthResponse = try await request("/api/register", method: "POST",
            body: ["username": username, "password": password, "display_name": displayName])
        token = data.token
        return data.user
    }
    func logout() async {
        _ = try? await request("/api/logout", method: "POST") as UserResponse
        token = nil
    }
    func me() async throws -> GcUser? {
        let data: UserResponse = try await request("/api/me")
        return data.user
    }
    func rooms() async throws -> [GcRoom] {
        let data: RoomsResponse = try await request("/api/rooms")
        return data.rooms
    }
    func messages(roomId: Int, after: Int? = nil, before: Int? = nil) async throws -> [GcMessage] {
        var path = "/api/rooms/\(roomId)/messages"
        if let after { path += "?after=\(after)" }
        if let before { path += "?before=\(before)" }
        let data: MessagesResponse = try await request(path)
        return data.messages
    }
    func send(roomId: Int, content: String, replyToId: Int? = nil) async throws -> GcMessage {
        var body: [String: Any] = ["content": content, "client_msg_id": UUID().uuidString]
        if let replyToId { body["reply_to_id"] = replyToId }
        let data: SendResponse = try await request("/api/rooms/\(roomId)/messages", method: "POST", body: body)
        return data.message
    }
    func recall(messageId: Int) async throws -> GcMessage {
        let data: SendResponse = try await request("/api/messages/\(messageId)/recall", method: "POST", body: [:])
        return data.message
    }
    func react(messageId: Int, emoji: String) async throws -> GcMessage {
        let data: SendResponse = try await request("/api/messages/\(messageId)/reactions", method: "POST",
            body: ["emoji": emoji])
        return data.message
    }
    func search(roomId: Int, query: String) async throws -> [GcMessage] {
        let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        let data: MessagesResponse = try await request("/api/rooms/\(roomId)/search?q=\(q)")
        return data.messages
    }
    func typing(roomId: Int) async {
        _ = try? await request("/api/rooms/\(roomId)/typing", method: "POST", body: [:]) as OkResponse
    }
    func setAnnouncement(roomId: Int, text: String) async throws {
        _ = try await request("/api/rooms/\(roomId)/announcement", method: "POST",
            body: ["announcement": text]) as OkResponse
    }
    func rename(roomId: Int, title: String) async throws {
        _ = try await request("/api/rooms/\(roomId)/rename", method: "POST", body: ["title": title]) as OkResponse
    }
    func kick(roomId: Int, userId: Int) async throws {
        _ = try await request("/api/rooms/\(roomId)/kick", method: "POST", body: ["user_id": userId]) as OkResponse
    }
    func transfer(roomId: Int, userId: Int) async throws {
        _ = try await request("/api/rooms/\(roomId)/transfer", method: "POST", body: ["user_id": userId]) as OkResponse
    }
    func leave(roomId: Int) async throws {
        _ = try await request("/api/rooms/\(roomId)/leave", method: "POST", body: [:]) as OkResponse
    }
    func invite(roomId: Int) async throws -> (code: String, days: Int) {
        let data: InviteResponse = try await request("/api/rooms/\(roomId)/invite", method: "POST", body: [:])
        return (data.code, data.expires_in_days ?? 7)
    }
    func users() async throws -> [GcUser] {
        let data: UsersResponse = try await request("/api/users")
        return data.users
    }
    func openDm(userId: Int) async throws -> Int {
        let data: RoomIdResponse = try await request("/api/dm", method: "POST", body: ["user_id": userId])
        return data.room_id
    }
    func fileData(fileId: Int) async throws -> Data {
        var req = URLRequest(url: baseURL.appendingPathComponent("gc-api/api/files/\(fileId)"))
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw APIError.http(code, "文件加载失败") }
        return data
    }
    func createRoom(title: String) async throws -> Int {
        let data: RoomIdResponse = try await request("/api/rooms", method: "POST", body: ["title": title])
        return data.room_id
    }
    func joinRoom(code: String) async throws -> Int {
        let data: RoomIdResponse = try await request("/api/rooms/join", method: "POST", body: ["code": code])
        return data.room_id
    }
    func markRead(roomId: Int, messageId: Int? = nil) async {
        var body: [String: Any] = [:]
        if let messageId { body["message_id"] = messageId }
        _ = try? await request("/api/rooms/\(roomId)/read", method: "POST", body: body) as OkResponse
    }
    func capabilities() async throws -> GcCapabilities {
        try await request("/api/capabilities")
    }
    func setCapability(kind: String, id: String, enabled: Bool) async throws -> GcCapabilities {
        try await request("/api/capabilities", method: "POST",
                          body: ["kind": kind, "id": id, "enabled": enabled])
    }
    func updateProfile(displayName: String) async throws -> GcUser {
        let data: UserResponse = try await request("/api/me/profile", method: "POST",
                                                   body: ["display_name": displayName])
        guard let user = data.user else { throw APIError.http(0, "更新失败") }
        return user
    }
    func uploadAvatar(_ imageData: Data) async throws -> GcUser {
        var req = URLRequest(url: baseURL.appendingPathComponent("gc-api/api/me/avatar"))
        req.httpMethod = "POST"
        req.setValue("image/png", forHTTPHeaderField: "Content-Type")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, _) = try await URLSession.shared.upload(for: req, from: imageData)
        let decoded = try JSONDecoder().decode(UserResponse.self, from: data)
        guard let user = decoded.user else { throw APIError.http(0, "上传失败") }
        return user
    }
    func avatarData(userId: Int) async -> Data? {
        var req = URLRequest(url: baseURL.appendingPathComponent("gc-api/api/users/\(userId)/avatar"))
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return try? await URLSession.shared.data(for: req).0
    }
    /// Authenticated preview URL for WKWebView: fetched as data, loaded locally.
    func previewData(path: String) async throws -> Data {
        var req = URLRequest(url: baseURL.appendingPathComponent(path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))))
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw APIError.http(code, "预览加载失败") }
        return data
    }
    func uploadFile(roomId: Int, data: Data, filename: String, mime: String) async throws -> GcMessage {
        let boundary = "daisy-\(UUID().uuidString)"
        var req = URLRequest(url: baseURL.appendingPathComponent("gc-api/api/rooms/\(roomId)/files"))
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        var body = Data()
        body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\nContent-Type: \(mime)\r\n\r\n".data(using: .utf8)!)
        body.append(data)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        let (respData, _) = try await URLSession.shared.upload(for: req, from: body)
        return try JSONDecoder().decode(SendResponse.self, from: respData).message
    }

    /// SSE stream; calls onEvent with the raw JSON object per frame.
    func streamEvents(onEvent: @escaping ([String: Any]) -> Void) async {
        while !Task.isCancelled {
            do {
                var req = URLRequest(url: baseURL.appendingPathComponent("gc-api/api/events"))
                req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
                let (bytes, response) = try await URLSession.shared.bytes(for: req)
                if (response as? HTTPURLResponse)?.statusCode == 401 { return }
                for try await line in bytes.lines {
                    if Task.isCancelled { return }
                    guard line.hasPrefix("data:") else { continue }
                    let json = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                    if let data = json.data(using: .utf8),
                       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                        onEvent(obj)
                    }
                }
            } catch {
                if Task.isCancelled { return }
            }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        }
    }
}

enum KeychainStore {
    private static let service = "com.daisy.ios"
    private static let account = "daisy.token"
    static func read() -> String? {
        // One-time migration from the old UserDefaults location.
        if let legacy = UserDefaults.standard.string(forKey: account) {
            write(legacy)
            UserDefaults.standard.removeObject(forKey: account)
            return legacy
        }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func write(_ value: String?) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        guard let value, let data = value.data(using: .utf8) else { return }
        var attrs = query
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(attrs as CFDictionary, nil)
    }
}
