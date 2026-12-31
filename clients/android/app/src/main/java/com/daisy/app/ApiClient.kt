package com.daisy.app

import android.content.Context
import android.content.SharedPreferences
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.UUID
import kotlin.coroutines.coroutineContext

class ApiException(val code: Int, message: String) : Exception(message)

/**
 * Talks to the existing daisy backend, no server changes needed:
 *  - website password: GET {base}/auth/token with Bearer <site password>
 *    (the WebUI tokenIssueSecret gate), validated once at login;
 *  - groupchat API under {base}/gc-api with a Bearer <redacted>,
 *    SSE at /gc-api/api/events for realtime messages.
 */
class ApiClient(context: Context) {
    private val appContext: Context = context.applicationContext
    private val prefs: SharedPreferences =
        appContext.getSharedPreferences("daisy", Context.MODE_PRIVATE)

    /** Material You dynamic color (Android 12+), user-toggleable in Settings. */
    var dynamicColor: Boolean
        get() = prefs.getBoolean(KEY_DYNAMIC_COLOR, true)
        set(value) { prefs.edit().putBoolean(KEY_DYNAMIC_COLOR, value).apply() }

    var serverUrl: String
        get() = (prefs.getString(KEY_SERVER, DEFAULT_SERVER) ?: DEFAULT_SERVER)
            .trim().trimEnd('/')
        set(value) {
            prefs.edit().putString(KEY_SERVER, value.trim().trimEnd('/')).apply()
        }

    /**
     * Session token, encrypted at rest with an Android Keystore AES-GCM key
     * (the key never leaves the TEE/StrongBox). A legacy plaintext value is
     * migrated on first read. Backup rules exclude this prefs file entirely.
     */
    var token: String?
        get() {
            val stored = prefs.getString(KEY_TOKEN, null) ?: return null
            if (!stored.startsWith(ENC_PREFIX)) {
                token = stored // migrate plaintext -> encrypted
                return stored
            }
            return runCatching {
                val raw = Base64.decode(stored.removePrefix(ENC_PREFIX), Base64.NO_WRAP)
                val cipher = Cipher.getInstance(TRANSFORMATION)
                cipher.init(
                    Cipher.DECRYPT_MODE,
                    keystoreKey(),
                    GCMParameterSpec(GCM_TAG_BITS, raw.copyOfRange(0, GCM_IV_BYTES)),
                )
                String(cipher.doFinal(raw.copyOfRange(GCM_IV_BYTES, raw.size)), Charsets.UTF_8)
            }.getOrNull()
        }
        set(value) {
            val edit = prefs.edit()
            if (value == null) {
                edit.remove(KEY_TOKEN)
            } else {
                val encrypted = runCatching {
                    val cipher = Cipher.getInstance(TRANSFORMATION)
                    cipher.init(Cipher.ENCRYPT_MODE, keystoreKey())
                    ENC_PREFIX + Base64.encodeToString(
                        cipher.iv + cipher.doFinal(value.toByteArray(Charsets.UTF_8)),
                        Base64.NO_WRAP,
                    )
                }.getOrNull()
                // Keystore unavailable (rare OEM bug): fall back to plaintext
                // rather than losing the session; backup exclusion still applies.
                edit.putString(KEY_TOKEN, encrypted ?: value)
            }
            edit.apply()
        }

    private fun keystoreKey(): SecretKey {
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (keyStore.getEntry(KEY_ALIAS, null) as? KeyStore.SecretKeyEntry)?.let {
            return it.secretKey
        }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
            .apply {
                init(
                    KeyGenParameterSpec.Builder(
                        KEY_ALIAS,
                        KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
                    )
                        .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                        .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                        .setKeySize(256)
                        .build(),
                )
            }
            .generateKey()
    }

    private fun gc(path: String) = "$serverUrl/gc-api$path"

    // -- low level ----------------------------------------------------------

    private data class Raw(val code: Int, val bytes: ByteArray)

    private fun rawRequest(
        url: String,
        method: String = "GET",
        body: ByteArray? = null,
        contentType: String? = null,
        bearer: String? = token,
        readTimeoutMs: Int = 30_000,
    ): Raw {
        val conn = (URL(url).openConnection() as HttpURLConnection).apply {
            requestMethod = method
            connectTimeout = 15_000
            readTimeout = readTimeoutMs
            instanceFollowRedirects = true
            if (bearer != null) setRequestProperty("Authorization", "Bearer $bearer")
            if (contentType != null) setRequestProperty("Content-Type", contentType)
            if (body != null) {
                doOutput = true
                setFixedLengthStreamingMode(body.size)
            }
        }
        try {
            if (body != null) conn.outputStream.use { it.write(body) }
            val code = conn.responseCode
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val bytes = stream?.use { it.readBytes() } ?: ByteArray(0)
            return Raw(code, bytes)
        } finally {
            conn.disconnect()
        }
    }

    private fun errorMessage(raw: Raw): String {
        val fromServer = runCatching {
            JSONObject(String(raw.bytes, Charsets.UTF_8)).optString("error")
        }.getOrNull()
        return if (!fromServer.isNullOrEmpty()) fromServer else "HTTP ${raw.code}"
    }

    private suspend fun jsonRequest(
        path: String,
        method: String = "GET",
        body: JSONObject? = null,
    ): JSONObject = withContext(Dispatchers.IO) {
        val raw = rawRequest(
            gc(path),
            method = method,
            body = body?.toString()?.toByteArray(Charsets.UTF_8),
            contentType = if (body != null) "application/json" else null,
        )
        if (raw.code !in 200..299) {
            if (raw.code == 401) token = null
            throw ApiException(raw.code, errorMessage(raw))
        }
        val text = String(raw.bytes, Charsets.UTF_8)
        if (text.isBlank()) JSONObject() else JSONObject(text)
    }

    private suspend fun bytesRequest(url: String): ByteArray = withContext(Dispatchers.IO) {
        val raw = rawRequest(url)
        if (raw.code !in 200..299) {
            if (raw.code == 401) token = null
            throw ApiException(raw.code, errorMessage(raw))
        }
        raw.bytes
    }

    // -- auth ---------------------------------------------------------------

    /**
     * Validate the website (WebUI) password against the gateway token gate.
     * Returns false when the server has no such gate configured (404/405),
     * throws ApiException(401) when the password is wrong.
     */
    suspend fun verifySitePassword(sitePassword: String): Boolean =
        withContext(Dispatchers.IO) {
            val raw = rawRequest("$serverUrl/auth/token", bearer = sitePassword)
            when (raw.code) {
                in 200..299 -> true
                404, 405 -> false
                401, 403 -> throw ApiException(raw.code, "网站密码不对")
                else -> throw ApiException(raw.code, errorMessage(raw))
            }
        }

    suspend fun login(username: String, password: String): GcUser {
        val data = jsonRequest(
            "/api/login", "POST",
            JSONObject().put("username", username).put("password", password),
        )
        data.optString("token").ifEmpty { null }?.let { token = it }
        return GcUser.fromJson(data.getJSONObject("user"))
    }

    suspend fun register(username: String, password: String, displayName: String): GcUser {
        val data = jsonRequest(
            "/api/register", "POST",
            JSONObject()
                .put("username", username)
                .put("password", password)
                .put("display_name", displayName),
        )
        data.optString("token").ifEmpty { null }?.let { token = it }
        return GcUser.fromJson(data.getJSONObject("user"))
    }

    suspend fun logout() {
        runCatching { jsonRequest("/api/logout", "POST", JSONObject()) }
        token = null
    }

    suspend fun me(): GcUser? {
        if (token == null) return null
        val data = jsonRequest("/api/me")
        return data.optJSONObject("user")?.let { GcUser.fromJson(it) }
    }

    // -- rooms & messages ---------------------------------------------------

    suspend fun rooms(): List<GcRoom> {
        val arr = jsonRequest("/api/rooms").optJSONArray("rooms") ?: return emptyList()
        return (0 until arr.length()).mapNotNull { i ->
            arr.optJSONObject(i)?.let { GcRoom.fromJson(it) }
        }
    }

    suspend fun messages(
        roomId: Int,
        after: Int? = null,
        before: Int? = null,
    ): List<GcMessage> {
        val path = when {
            after != null -> "/api/rooms/$roomId/messages?after=$after"
            before != null -> "/api/rooms/$roomId/messages?before=$before"
            else -> "/api/rooms/$roomId/messages"
        }
        val arr = jsonRequest(path).optJSONArray("messages") ?: return emptyList()
        return (0 until arr.length()).mapNotNull { i ->
            arr.optJSONObject(i)?.let { GcMessage.fromJson(it) }
        }
    }

    suspend fun send(roomId: Int, content: String, replyToId: Int? = null): GcMessage {
        val body = JSONObject()
            .put("content", content)
            .put("client_msg_id", UUID.randomUUID().toString())
        if (replyToId != null) body.put("reply_to_id", replyToId)
        val data = jsonRequest("/api/rooms/$roomId/messages", "POST", body)
        return GcMessage.fromJson(data.getJSONObject("message"))
    }

    suspend fun createRoom(title: String): Int =
        jsonRequest("/api/rooms", "POST", JSONObject().put("title", title)).optInt("room_id")

    suspend fun joinRoom(code: String): Int =
        jsonRequest("/api/rooms/join", "POST", JSONObject().put("code", code)).optInt("room_id")

    /** Returns the invite code for a room (POST /api/rooms/{id}/invite). */
    suspend fun createInvite(roomId: Int): String =
        jsonRequest("/api/rooms/$roomId/invite", "POST", JSONObject()).optString("code")

    suspend fun markRead(roomId: Int, messageId: Int? = null) {
        val body = JSONObject()
        if (messageId != null) body.put("message_id", messageId)
        runCatching { jsonRequest("/api/rooms/$roomId/read", "POST", body) }
    }

    suspend fun users(): List<GcUser> {
        val arr = jsonRequest("/api/users").optJSONArray("users") ?: return emptyList()
        return (0 until arr.length()).mapNotNull { i -> arr.optJSONObject(i)?.let { GcUser.fromJson(it) } }
    }

    suspend fun openDm(userId: Int): Int =
        jsonRequest("/api/dm", "POST", JSONObject().put("user_id", userId)).optInt("room_id")

    suspend fun typing(roomId: Int) {
        runCatching { jsonRequest("/api/rooms/$roomId/typing", "POST", JSONObject()) }
    }

    suspend fun search(roomId: Int, query: String): List<GcMessage> {
        val q = URLEncoder.encode(query, "UTF-8")
        val arr = jsonRequest("/api/rooms/$roomId/search?q=$q").optJSONArray("messages")
            ?: return emptyList()
        return (0 until arr.length()).mapNotNull { i -> arr.optJSONObject(i)?.let { GcMessage.fromJson(it) } }
    }

    suspend fun recall(messageId: Int): GcMessage =
        GcMessage.fromJson(
            jsonRequest("/api/messages/$messageId/recall", "POST", JSONObject())
                .getJSONObject("message"),
        )

    suspend fun react(messageId: Int, emoji: String): GcMessage =
        GcMessage.fromJson(
            jsonRequest(
                "/api/messages/$messageId/reactions", "POST",
                JSONObject().put("emoji", emoji),
            ).getJSONObject("message"),
        )

    suspend fun renameRoom(roomId: Int, title: String) {
        jsonRequest("/api/rooms/$roomId/rename", "POST", JSONObject().put("title", title))
    }

    suspend fun setAnnouncement(roomId: Int, announcement: String) {
        jsonRequest(
            "/api/rooms/$roomId/announcement", "POST",
            JSONObject().put("announcement", announcement),
        )
    }

    suspend fun kick(roomId: Int, userId: Int) {
        jsonRequest("/api/rooms/$roomId/kick", "POST", JSONObject().put("user_id", userId))
    }

    suspend fun transfer(roomId: Int, userId: Int) {
        jsonRequest("/api/rooms/$roomId/transfer", "POST", JSONObject().put("user_id", userId))
    }

    suspend fun leaveRoom(roomId: Int) {
        jsonRequest("/api/rooms/$roomId/leave", "POST", JSONObject())
    }

    suspend fun uploadFile(
        roomId: Int,
        bytes: ByteArray,
        filename: String,
        mime: String,
    ): GcMessage = withContext(Dispatchers.IO) {
        val boundary = "daisy-" + UUID.randomUUID().toString()
        val head = (
            "--$boundary\r\n" +
                "Content-Disposition: form-data; name=\"file\"; " +
                "filename=\"${filename.replace("\"", "")}\"\r\n" +
                "Content-Type: $mime\r\n\r\n"
            ).toByteArray(Charsets.UTF_8)
        val tail = "\r\n--$boundary--\r\n".toByteArray(Charsets.UTF_8)
        val raw = rawRequest(
            gc("/api/rooms/$roomId/files"),
            method = "POST",
            body = head + bytes + tail,
            contentType = "multipart/form-data; boundary=$boundary",
            readTimeoutMs = 120_000,
        )
        if (raw.code !in 200..299) throw ApiException(raw.code, errorMessage(raw))
        GcMessage.fromJson(JSONObject(String(raw.bytes, Charsets.UTF_8)).getJSONObject("message"))
    }

    suspend fun fileBytes(fileId: Int): ByteArray = bytesRequest(gc("/api/files/$fileId"))

    /** Authenticated preview fetch; [path] is like /gc-api/api/rooms/1/preview/x.html */
    suspend fun previewBytes(path: String): ByteArray {
        val normalized = if (path.startsWith("/")) path else "/$path"
        return bytesRequest(serverUrl + normalized)
    }

    // -- capabilities / profile ----------------------------------------------

    suspend fun capabilities(): GcCapabilities =
        GcCapabilities.fromJson(jsonRequest("/api/capabilities"))

    suspend fun setCapability(kind: String, id: String, enabled: Boolean): GcCapabilities =
        GcCapabilities.fromJson(
            jsonRequest(
                "/api/capabilities", "POST",
                JSONObject().put("kind", kind).put("id", id).put("enabled", enabled),
            ),
        )

    suspend fun updateProfile(displayName: String): GcUser {
        val data = jsonRequest(
            "/api/me/profile", "POST",
            JSONObject().put("display_name", displayName),
        )
        val user = data.optJSONObject("user") ?: throw ApiException(0, "更新失败")
        return GcUser.fromJson(user)
    }

    suspend fun uploadAvatar(bytes: ByteArray, mime: String): GcUser =
        withContext(Dispatchers.IO) {
            val raw = rawRequest(
                gc("/api/me/avatar"),
                method = "POST",
                body = bytes,
                contentType = mime,
                readTimeoutMs = 60_000,
            )
            if (raw.code !in 200..299) throw ApiException(raw.code, errorMessage(raw))
            val user = JSONObject(String(raw.bytes, Charsets.UTF_8)).optJSONObject("user")
                ?: throw ApiException(0, "上传失败")
            GcUser.fromJson(user)
        }

    suspend fun avatarBytes(userId: Int): ByteArray? =
        runCatching { bytesRequest(gc("/api/users/$userId/avatar")) }.getOrNull()

    // -- realtime -------------------------------------------------------------

    /**
     * SSE stream on /gc-api/api/events. Reconnects with a fixed pause until
     * the calling coroutine is cancelled; stops for good on 401.
     */
    suspend fun streamEvents(onEvent: (JSONObject) -> Unit) {
        while (coroutineContext.isActive) {
            val bearer = token ?: return
            var unauthorized = false
            withContext(Dispatchers.IO) {
                val conn = (URL(gc("/api/events")).openConnection() as HttpURLConnection).apply {
                    requestMethod = "GET"
                    connectTimeout = 15_000
                    readTimeout = 0 // long-lived stream; server sends keepalives
                    setRequestProperty("Accept", "text/event-stream")
                    setRequestProperty("Authorization", "Bearer $bearer")
                }
                try {
                    if (conn.responseCode == 401) {
                        unauthorized = true
                        return@withContext
                    }
                    BufferedReader(InputStreamReader(conn.inputStream, Charsets.UTF_8)).use { reader ->
                        while (coroutineContext.isActive) {
                            val line = reader.readLine() ?: break
                            if (!line.startsWith("data:")) continue
                            val json = line.substring(5).trim()
                            if (json.isEmpty()) continue
                            runCatching { JSONObject(json) }.getOrNull()?.let(onEvent)
                        }
                    }
                } catch (_: Exception) {
                    // dropped stream / offline: fall through to reconnect
                } finally {
                    conn.disconnect()
                }
            }
            if (unauthorized) {
                token = null
                return
            }
            if (coroutineContext.isActive) delay(3_000)
        }
    }

    companion object {
        const val DEFAULT_SERVER = "https://daisy-shan.duckdns.org"
        private const val KEY_SERVER = "daisy.serverURL"
        private const val KEY_TOKEN = "daisy.token"
        private const val KEY_DYNAMIC_COLOR = "daisy.dynamicColor"
        private const val KEY_ALIAS = "daisy.token.key"
        private const val ENC_PREFIX = "enc:v1:"
        private const val TRANSFORMATION = "AES/GCM/NoPadding"
        private const val GCM_IV_BYTES = 12
        private const val GCM_TAG_BITS = 128

        fun encodeSegment(value: String): String =
            URLEncoder.encode(value, "UTF-8").replace("+", "%20")
    }
}
