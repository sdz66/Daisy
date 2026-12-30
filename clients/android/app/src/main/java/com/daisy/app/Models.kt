package com.daisy.app

import org.json.JSONArray
import org.json.JSONObject

/** Mirrors the groupchat API payloads (same shapes as clients/ios Models). */

data class GcUser(
    val id: Int,
    val username: String,
    val displayName: String,
    val color: String?,
    val hasAvatar: Boolean,
    val avatarUpdatedAt: Long,
) {
    companion object {
        fun fromJson(o: JSONObject) = GcUser(
            id = o.optInt("id"),
            username = o.optString("username"),
            displayName = o.optString("display_name", o.optString("username")),
            color = o.optString("color").ifEmpty { null },
            hasAvatar = o.optBoolean("has_avatar"),
            avatarUpdatedAt = o.optLong("avatar_updated_at"),
        )
    }
}

data class GcMember(
    val id: Int,
    val username: String,
    val displayName: String,
    val color: String?,
    val role: String?,
    val online: Boolean,
    val hasAvatar: Boolean,
    val lastReadMessageId: Int = 0,
    val avatarUpdatedAt: Long = 0,
) {
    companion object {
        fun fromJson(o: JSONObject) = GcMember(
            id = o.optInt("id"),
            username = o.optString("username"),
            displayName = o.optString("display_name", o.optString("username")),
            color = o.optString("color").ifEmpty { null },
            role = o.optString("role").ifEmpty { null },
            online = o.optBoolean("online"),
            hasAvatar = o.optBoolean("has_avatar"),
            lastReadMessageId = o.optInt("last_read_message_id"),
            avatarUpdatedAt = o.optLong("avatar_updated_at"),
        )
    }
}

data class GcRoom(
    val id: Int,
    val kind: String,
    val title: String,
    val announcement: String?,
    val unread: Int,
    val mentioned: Boolean,
    val lastMsg: String?,
    val lastSender: String?,
    val lastAt: Double?,
    val members: List<GcMember>,
    val myRole: String? = null,
    val lastId: Int = 0,
) {
    val isPrivateAgent: Boolean get() = kind == "private_agent"

    companion object {
        fun fromJson(o: JSONObject): GcRoom {
            val members = mutableListOf<GcMember>()
            val arr: JSONArray? = o.optJSONArray("members")
            if (arr != null) {
                for (i in 0 until arr.length()) {
                    arr.optJSONObject(i)?.let { members += GcMember.fromJson(it) }
                }
            }
            return GcRoom(
                id = o.optInt("id"),
                kind = o.optString("kind"),
                title = o.optString("title"),
                announcement = o.optString("announcement").ifEmpty { null },
                unread = o.optInt("unread"),
                mentioned = o.optBoolean("mentioned"),
                lastMsg = o.optString("last_msg").ifEmpty { null },
                lastSender = o.optString("last_sender").ifEmpty { null },
                lastAt = if (o.has("last_at") && !o.isNull("last_at")) o.optDouble("last_at") else null,
                members = members,
                myRole = o.optString("my_role").ifEmpty { null },
                lastId = o.optInt("last_id"),
            )
        }
    }
}

data class GcFile(val id: Int, val name: String, val mime: String, val size: Long) {
    val isImage: Boolean get() = mime.startsWith("image/")
    val isAudio: Boolean get() = mime.startsWith("audio/") ||
        listOf(".mp3", ".m4a", ".wav", ".ogg", ".webm", ".aac").any { name.lowercase().endsWith(it) }
    val isVideo: Boolean get() = mime.startsWith("video/") ||
        listOf(".mp4", ".mov", ".webm").any { name.lowercase().endsWith(it) }

    companion object {
        fun fromJson(o: JSONObject) = GcFile(
            id = o.optInt("id"),
            name = o.optString("name", "file"),
            mime = o.optString("mime", "application/octet-stream"),
            size = o.optLong("size"),
        )
    }
}

data class GcReply(val id: Int, val senderName: String, val content: String)

data class GcReaction(val emoji: String, val count: Int, val users: List<Int>) {
    companion object {
        fun fromJson(o: JSONObject): GcReaction {
            val users = mutableListOf<Int>()
            val arr = o.optJSONArray("users")
            if (arr != null) for (i in 0 until arr.length()) users += arr.optInt(i)
            return GcReaction(o.optString("emoji"), o.optInt("count", users.size), users)
        }
    }
}

data class PreviewLink(val name: String, val path: String) {
    val isHtml: Boolean
        get() = name.lowercase().endsWith(".html") || name.lowercase().endsWith(".htm")
    val isImage: Boolean
        get() = listOf(".png", ".jpg", ".jpeg", ".gif", ".webp").any { name.lowercase().endsWith(it) }
}

data class GcMessage(
    val id: Int,
    val roomId: Int,
    val senderId: Int,
    val senderName: String,
    val kind: String,
    val content: String,
    val createdAt: Double,
    val file: GcFile?,
    val recalled: Boolean,
    val replyTo: GcReply?,
    val reactions: List<GcReaction> = emptyList(),
    val readBy: List<Int> = emptyList(),
    val readCount: Int = 0,
    val mentions: List<String> = emptyList(),
) {
    /** Preview links the agent emits: [name](/gc-api/api/rooms/<id>/preview/<path>) */
    val previewLinks: List<PreviewLink>
        get() = PREVIEW_REGEX.findAll(content).map {
            PreviewLink(it.groupValues[1], it.groupValues[2])
        }.toList()

    val displayText: String
        get() {
            var text = content
            for (link in previewLinks) {
                text = text.replace("[${link.name}](${link.path})", link.name)
            }
            return text.trim()
        }

    companion object {
        private val PREVIEW_REGEX = Regex("""\[([^\]]+)\]\((/gc-api/api/rooms/\d+/preview/[^)\s]+)\)""")

        fun fromJson(o: JSONObject): GcMessage {
            val reply = o.optJSONObject("reply_to")?.let {
                GcReply(it.optInt("id"), it.optString("sender_name"), it.optString("content"))
            }
            val reactions = mutableListOf<GcReaction>()
            o.optJSONArray("reactions")?.let { arr ->
                for (i in 0 until arr.length()) arr.optJSONObject(i)?.let { reactions += GcReaction.fromJson(it) }
            }
            val readBy = mutableListOf<Int>()
            o.optJSONArray("read_by")?.let { arr -> for (i in 0 until arr.length()) readBy += arr.optInt(i) }
            val mentions = mutableListOf<String>()
            o.optJSONArray("mentions")?.let { arr -> for (i in 0 until arr.length()) mentions += arr.optString(i) }
            return GcMessage(
                id = o.optInt("id"),
                roomId = o.optInt("room_id"),
                senderId = o.optInt("sender_id"),
                senderName = o.optString("sender_name"),
                kind = o.optString("kind", "text"),
                content = o.optString("content"),
                createdAt = o.optDouble("created_at"),
                file = o.optJSONObject("file")?.let { GcFile.fromJson(it) },
                recalled = o.optBoolean("recalled"),
                replyTo = reply,
                reactions = reactions,
                readBy = readBy,
                readCount = o.optInt("read_count", readBy.size),
                mentions = mentions,
            )
        }
    }
}

data class GcCapability(
    val id: String,
    val name: String,
    val description: String?,
    val enabled: Boolean,
) {
    companion object {
        fun fromJson(o: JSONObject) = GcCapability(
            id = o.optString("id"),
            name = o.optString("name", o.optString("id")),
            description = o.optString("description").ifEmpty { null },
            enabled = o.optBoolean("enabled"),
        )
    }
}

data class GcCapabilities(
    val tools: List<GcCapability>,
    val skills: List<GcCapability>,
    val model: String,
    val note: String?,
) {
    companion object {
        fun fromJson(o: JSONObject): GcCapabilities {
            fun list(key: String): List<GcCapability> {
                val arr = o.optJSONArray(key) ?: return emptyList()
                return (0 until arr.length()).mapNotNull { i ->
                    arr.optJSONObject(i)?.let { GcCapability.fromJson(it) }
                }
            }
            return GcCapabilities(
                tools = list("tools"),
                skills = list("skills"),
                model = o.optString("model"),
                note = o.optString("note").ifEmpty { null },
            )
        }
    }
}
