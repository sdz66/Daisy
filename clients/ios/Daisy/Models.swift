import Foundation

struct GcUser: Codable, Identifiable, Hashable {
    var id: Int
    var username: String
    var displayName: String
    var color: String? = nil
    var hasAvatar: Bool? = nil
    var avatarUpdatedAt: Int? = nil
    enum CodingKeys: String, CodingKey {
        case id, username, color
        case displayName = "display_name"
        case hasAvatar = "has_avatar"
        case avatarUpdatedAt = "avatar_updated_at"
    }
}

struct GcMember: Codable, Identifiable, Hashable {
    var id: Int
    var username: String
    var displayName: String
    var color: String? = nil
    var role: String? = nil
    var online: Bool? = nil
    var hasAvatar: Bool? = nil
    var lastReadMessageId: Int? = nil
    enum CodingKeys: String, CodingKey {
        case id, username, color, role, online
        case displayName = "display_name"
        case hasAvatar = "has_avatar"
        case lastReadMessageId = "last_read_message_id"
    }
}

struct GcRoom: Codable, Identifiable, Hashable {
    var id: Int
    var kind: String
    var title: String
    var announcement: String? = nil
    var unread: Int
    var mentioned: Bool? = nil
    var lastMsg: String? = nil
    var lastSender: String? = nil
    var lastAt: Double? = nil
    var myRole: String? = nil
    var lastId: Int? = nil
    var members: [GcMember]
    enum CodingKeys: String, CodingKey {
        case id, kind, title, announcement, unread, mentioned, members
        case lastMsg = "last_msg"
        case lastSender = "last_sender"
        case lastAt = "last_at"
        case myRole = "my_role"
        case lastId = "last_id"
    }
    var isPrivateAgent: Bool { kind == "private_agent" }
}

struct GcFile: Codable, Hashable {
    var id: Int
    var name: String
    var mime: String
    var size: Int
}

struct GcReply: Codable, Hashable {
    var id: Int
    var senderName: String
    var content: String
    enum CodingKeys: String, CodingKey {
        case id, content
        case senderName = "sender_name"
    }
}

struct GcReaction: Codable, Hashable {
    var emoji: String
    var count: Int
    var users: [Int]
}

struct GcMessage: Codable, Identifiable, Hashable {
    var id: Int
    var roomId: Int
    var senderId: Int
    var senderName: String
    var kind: String
    var content: String
    var createdAt: Double
    var file: GcFile? = nil
    var recalled: Bool? = nil
    var replyTo: GcReply? = nil
    var reactions: [GcReaction]? = nil
    var mentions: [String]? = nil
    var readBy: [Int]? = nil
    var readCount: Int? = nil
    enum CodingKeys: String, CodingKey {
        case id, kind, content, file, recalled, reactions, mentions
        case roomId = "room_id"
        case senderId = "sender_id"
        case senderName = "sender_name"
        case createdAt = "created_at"
        case replyTo = "reply_to"
        case readBy = "read_by"
        case readCount = "read_count"
    }
    /// Preview links the agent emits: [name](/gc-api/api/rooms/<id>/preview/<path>)
    var previewLinks: [(name: String, path: String)] {
        let pattern = #"\[([^\]]+)\]\((/gc-api/api/rooms/\d+/preview/[^)\s]+)\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = content as NSString
        return regex.matches(in: content, range: NSRange(location: 0, length: ns.length)).map {
            (ns.substring(with: $0.range(at: 1)), ns.substring(with: $0.range(at: 2)))
        }
    }
    var displayText: String {
        var text = content
        for link in previewLinks {
            text = text.replacingOccurrences(of: "[\(link.name)](\(link.path))", with: link.name)
        }
        return text
    }
}

struct GcCapability: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var description: String? = nil
    var enabled: Bool
}

struct GcCapabilities: Codable {
    var tools: [GcCapability]
    var skills: [GcCapability]
    var model: String
    var note: String? = nil
}
