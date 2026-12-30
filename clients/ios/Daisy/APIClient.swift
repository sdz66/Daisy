import Foundation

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
    var token: String? {
        get { UserDefaults.standard.string(forKey: "daisy.token") }
        set { UserDefaults.standard.set(newValue, forKey: "daisy.token") }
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
    func messages(roomId: Int, after: Int? = nil) async throws -> [GcMessage] {
        var path = "/api/rooms/\(roomId)/messages"
        if let after { path += "?after=\(after)" }
        let data: MessagesResponse = try await request(path)
        return data.messages
    }
    func send(roomId: Int, content: String) async throws -> GcMessage {
        let data: SendResponse = try await request("/api/rooms/\(roomId)/messages", method: "POST",
            body: ["content": content, "client_msg_id": UUID().uuidString])
        return data.message
    }
    func createRoom(title: String) async throws -> Int {
        let data: RoomIdResponse = try await request("/api/rooms", method: "POST", body: ["title": title])
        return data.room_id
    }
    func joinRoom(code: String) async throws -> Int {
        let data: RoomIdResponse = try await request("/api/rooms/join", method: "POST", body: ["code": code])
        return data.room_id
    }
    func markRead(roomId: Int) async {
        _ = try? await request("/api/rooms/\(roomId)/read", method: "POST", body: [:]) as UserResponse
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
