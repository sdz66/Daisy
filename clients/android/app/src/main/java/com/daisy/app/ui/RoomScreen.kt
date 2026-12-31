package com.daisy.app.ui

import android.Manifest
import android.content.pm.PackageManager
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import com.daisy.app.AppState
import com.daisy.app.GcFile
import com.daisy.app.GcMember
import com.daisy.app.GcMessage
import com.daisy.app.GcRoom
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

private data class PreviewTarget(val name: String, val loadBytes: suspend () -> ByteArray)

private data class MentionCandidate(
    val username: String,
    val label: String,
    val member: GcMember? = null,
)

private val REACTION_EMOJIS = listOf("👍", "❤️", "😂", "🎉", "👀", "🙏")
private const val PAGE_SIZE = 100

/** Holds the in-flight voice recorder so it survives recomposition. */
private class RecorderHolder {
    var recorder: MediaRecorder? = null
    var file: File? = null
    var startedAt: Long = 0L
}

/** Holds the shared audio player (one voice message plays at a time). */
private class PlayerHolder {
    var player: MediaPlayer? = null
}

@Composable
fun RoomScreen(
    state: AppState,
    room: GcRoom,
    isHome: Boolean = false,
    onBack: (() -> Unit)? = null,
    onLeft: (() -> Unit)? = null,
) {
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val clipboard = LocalClipboardManager.current
    // Rooms refresh on every SSE frame in AppState; prefer the live copy so
    // title / announcement / members / online / my_role stay current.
    val liveRoom = state.rooms.firstOrNull { it.id == room.id } ?: room
    val meId = state.me?.id ?: -1
    val isGroup = liveRoom.kind == "group"

    val messages = remember(room.id) { mutableStateListOf<GcMessage>() }
    var draft by remember(room.id) { mutableStateOf("") }
    var sending by remember { mutableStateOf(false) }
    var loaded by remember(room.id) { mutableStateOf(false) }
    var hasEarlier by remember(room.id) { mutableStateOf(false) }
    var loadingEarlier by remember { mutableStateOf(false) }
    var preview by remember { mutableStateOf<PreviewTarget?>(null) }
    var inviteCode by remember { mutableStateOf<String?>(null) }
    var inviteBusy by remember { mutableStateOf(false) }
    var replyTo by remember(room.id) { mutableStateOf<GcMessage?>(null) }
    var searchOpen by remember { mutableStateOf(false) }
    var settingsOpen by remember { mutableStateOf(false) }
    var notice by remember { mutableStateOf<String?>(null) }
    var showMicRationale by remember { mutableStateOf(false) }
    var highlightId by remember { mutableStateOf<Int?>(null) }
    var titleOverride by remember(room.id) { mutableStateOf<String?>(null) }
    var announcementOverride by remember(room.id) { mutableStateOf<String?>(null) }
    var announcementSeen by remember(room.id) { mutableStateOf(false) }
    val typingUntil = remember(room.id) { mutableStateMapOf<String, Long>() }
    var toolHint by remember(room.id) { mutableStateOf<String?>(null) }
    var toolHintAt by remember(room.id) { mutableStateOf(0L) }
    var lastTypingSentAt by remember(room.id) { mutableStateOf(0L) }
    var stickBottom by remember(room.id) { mutableStateOf(true) }
    val listState = rememberLazyListState()

    // Voice recording / playback.
    val recorderHolder = remember { RecorderHolder() }
    var recording by remember { mutableStateOf(false) }
    var recordSeconds by remember { mutableStateOf(0) }
    val playerHolder = remember { PlayerHolder() }
    var playingFileId by remember { mutableStateOf<Int?>(null) }
    var audioPaused by remember { mutableStateOf(false) }
    var audioLoadingId by remember { mutableStateOf<Int?>(null) }

    DisposableEffect(room.id) {
        onDispose {
            runCatching { recorderHolder.recorder?.stop() }
            runCatching { recorderHolder.recorder?.release() }
            recorderHolder.recorder = null
            recorderHolder.file?.delete()
            runCatching { playerHolder.player?.release() }
            playerHolder.player = null
        }
    }

    // Announcement/title from SSE wins until the refreshed room catches up.
    LaunchedEffect(liveRoom.announcement) {
        if (announcementSeen && announcementOverride == liveRoom.announcement) {
            announcementOverride = null
            announcementSeen = false
        }
    }
    LaunchedEffect(liveRoom.title) {
        if (titleOverride != null && titleOverride == liveRoom.title) titleOverride = null
    }
    val displayTitle = titleOverride ?: liveRoom.title
    val displayAnnouncement = if (announcementSeen) announcementOverride else liveRoom.announcement

    fun append(message: GcMessage) {
        val index = messages.indexOfFirst { it.id == message.id }
        if (index >= 0) {
            messages[index] = message
        } else {
            messages += message
            messages.sortBy { it.id }
        }
    }

    suspend fun catchUp() {
        val after = messages.lastOrNull()?.id
        runCatching { state.api.messages(room.id, after = after) }
            .getOrDefault(emptyList())
            .forEach { append(it) }
    }

    fun headerOffset(): Int = if (hasEarlier && messages.isNotEmpty()) 1 else 0

    suspend fun jumpToMessage(messageId: Int) {
        if (messages.none { it.id == messageId }) {
            // Not loaded yet: pull the page ending at that message.
            val page = runCatching {
                state.api.messages(room.id, before = messageId + 1)
            }.getOrDefault(emptyList())
            page.forEach { append(it) }
            if (page.isNotEmpty()) {
                hasEarlier = messages.firstOrNull()?.let { first ->
                    page.size >= PAGE_SIZE || first.id > 1 && hasEarlier
                } ?: hasEarlier
            }
            delay(60)
        }
        val index = messages.indexOfFirst { it.id == messageId }
        if (index < 0) {
            notice = "这条消息不在当前记录里"
            return
        }
        stickBottom = false
        highlightId = messageId
        listState.animateScrollToItem(index + headerOffset())
        delay(1_600)
        if (highlightId == messageId) highlightId = null
    }

    fun sendText(text: String) {
        val content = text.trim()
        if (content.isEmpty() || sending) return
        sending = true
        val replyId = replyTo?.id
        scope.launch {
            try {
                val message = state.api.send(room.id, content, replyToId = replyId)
                draft = ""
                replyTo = null
                stickBottom = true
                append(message)
                // Agent reply normally arrives over SSE; poll once as backup.
                delay(2_500)
                catchUp()
            } catch (e: Exception) {
                state.errorMessage = e.message
            } finally {
                sending = false
            }
        }
    }

    fun onDraftChange(value: String) {
        draft = value
        val now = System.currentTimeMillis()
        if (value.isNotBlank() && now - lastTypingSentAt > 2_500) {
            lastTypingSentAt = now
            scope.launch { state.api.typing(room.id) }
        }
    }

    fun react(message: GcMessage, emoji: String) {
        scope.launch {
            try {
                append(state.api.react(message.id, emoji))
            } catch (e: Exception) {
                state.errorMessage = e.message
            }
        }
    }

    fun recall(message: GcMessage) {
        scope.launch {
            try {
                append(state.api.recall(message.id))
            } catch (e: Exception) {
                state.errorMessage = e.message
            }
        }
    }

    fun loadEarlier() {
        val first = messages.firstOrNull() ?: return
        if (loadingEarlier) return
        loadingEarlier = true
        val firstVisible = listState.firstVisibleItemIndex
        val firstOffset = listState.firstVisibleItemScrollOffset
        scope.launch {
            try {
                val page = state.api.messages(room.id, before = first.id)
                val known = messages.map { it.id }.toSet()
                val fresh = page.filter { it.id !in known }.sortedBy { it.id }
                val hadHeader = hasEarlier
                hasEarlier = page.size >= PAGE_SIZE
                if (fresh.isNotEmpty()) {
                    messages.addAll(0, fresh)
                    delay(60)
                    val shift = fresh.size + (if (hasEarlier) 1 else 0) - (if (hadHeader) 1 else 0)
                    listState.scrollToItem(
                        (firstVisible + shift).coerceAtLeast(0),
                        firstOffset,
                    )
                }
            } catch (e: Exception) {
                state.errorMessage = e.message
            } finally {
                loadingEarlier = false
            }
        }
    }

    // -- voice ---------------------------------------------------------------

    fun stopRecordingAndUpload() {
        val recorder = recorderHolder.recorder ?: return
        val file = recorderHolder.file
        recorderHolder.recorder = null
        recorderHolder.file = null
        recording = false
        val stopped = runCatching { recorder.stop() }.isSuccess
        runCatching { recorder.release() }
        if (!stopped || file == null || !file.exists() || file.length() == 0L) {
            file?.delete()
            notice = "录音太短了"
            return
        }
        scope.launch {
            try {
                val bytes = withContext(Dispatchers.IO) { file.readBytes() }
                stickBottom = true
                append(state.api.uploadFile(room.id, bytes, file.name, "audio/mp4"))
            } catch (e: Exception) {
                state.errorMessage = e.message
            } finally {
                file.delete()
            }
        }
    }

    @Suppress("DEPRECATION")
    fun startRecording() {
        if (recording) return
        try {
            val file = File(context.cacheDir, "voice-${System.currentTimeMillis()}.m4a")
            val recorder = MediaRecorder().apply {
                setAudioSource(MediaRecorder.AudioSource.MIC)
                setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                setAudioEncodingBitRate(64_000)
                setAudioSamplingRate(44_100)
                setOutputFile(file.absolutePath)
                prepare()
                start()
            }
            recorderHolder.recorder = recorder
            recorderHolder.file = file
            recorderHolder.startedAt = System.currentTimeMillis()
            recordSeconds = 0
            recording = true
        } catch (e: Exception) {
            runCatching { recorderHolder.recorder?.release() }
            recorderHolder.recorder = null
            recorderHolder.file?.delete()
            recorderHolder.file = null
            notice = "录音启动失败：${e.message ?: "麦克风不可用"}"
        }
    }

    val micPermissionLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission(),
    ) { granted ->
        if (granted) startRecording() else notice = "需要麦克风权限才能发语音"
    }

    fun toggleRecording() {
        if (recording) {
            stopRecordingAndUpload()
            return
        }
        val granted = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.RECORD_AUDIO,
        ) == PackageManager.PERMISSION_GRANTED
        if (granted) {
            startRecording()
        } else if ((context as? android.app.Activity)
                ?.shouldShowRequestPermissionRationale(Manifest.permission.RECORD_AUDIO) == true
        ) {
            // Previously denied: explain why before asking again.
            showMicRationale = true
        } else {
            micPermissionLauncher.launch(Manifest.permission.RECORD_AUDIO)
        }
    }

    LaunchedEffect(recording) {
        while (recording) {
            recordSeconds =
                ((System.currentTimeMillis() - recorderHolder.startedAt) / 1000).toInt()
            delay(500)
        }
    }

    fun toggleAudio(file: GcFile) {
        val player = playerHolder.player
        if (playingFileId == file.id && player != null) {
            if (audioPaused) {
                runCatching { player.start() }
                audioPaused = false
            } else {
                runCatching { player.pause() }
                audioPaused = true
            }
            return
        }
        if (audioLoadingId != null) return
        audioLoadingId = file.id
        scope.launch {
            try {
                val bytes = state.api.fileBytes(file.id)
                val safeName = file.name.replace(Regex("[^A-Za-z0-9._-]"), "_")
                val cache = File(context.cacheDir, "audio-${file.id}-$safeName")
                withContext(Dispatchers.IO) { cache.writeBytes(bytes) }
                runCatching { playerHolder.player?.release() }
                val fresh = MediaPlayer().apply {
                    setDataSource(cache.absolutePath)
                    setOnCompletionListener {
                        playingFileId = null
                        audioPaused = false
                    }
                    prepare()
                    start()
                }
                playerHolder.player = fresh
                playingFileId = file.id
                audioPaused = false
            } catch (e: Exception) {
                state.errorMessage = e.message ?: "音频播放失败"
            } finally {
                audioLoadingId = null
            }
        }
    }

    val attachLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.GetContent(),
    ) { uri: Uri? ->
        if (uri == null) return@rememberLauncherForActivityResult
        scope.launch {
            try {
                val resolver = context.contentResolver
                val mime = resolver.getType(uri) ?: "application/octet-stream"
                var filename = "file"
                resolver.query(uri, null, null, null, null)?.use { cursor ->
                    val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0 && cursor.moveToFirst()) {
                        cursor.getString(idx)?.let { filename = it }
                    }
                }
                val bytes = withContext(Dispatchers.IO) {
                    resolver.openInputStream(uri)?.use { it.readBytes() }
                } ?: throw IllegalStateException("读不到这个文件")
                stickBottom = true
                append(state.api.uploadFile(room.id, bytes, filename, mime))
            } catch (e: Exception) {
                state.errorMessage = e.message
            }
        }
    }

    // Initial load + mark read.
    LaunchedEffect(room.id) {
        val initial = runCatching { state.api.messages(room.id) }.getOrDefault(emptyList())
        messages.clear()
        messages.addAll(initial.sortedBy { it.id })
        hasEarlier = initial.size >= PAGE_SIZE
        loaded = true
        stickBottom = true
        state.api.markRead(room.id, messages.lastOrNull()?.id)
        state.refreshRooms()
    }

    // Realtime via SSE.
    LaunchedEffect(room.id) {
        state.events.collect { event ->
            val type = event.optString("type")
            val eventRoomId = if (event.has("room_id")) event.optInt("room_id") else null
            val inRoom = eventRoomId == null || eventRoomId == room.id
            when (type) {
                "message", "room_message", "recall", "reaction" -> {
                    val raw: JSONObject? = event.optJSONObject("message")
                    val message = raw?.let {
                        runCatching { GcMessage.fromJson(it) }.getOrNull()
                    }
                    if (message != null && message.roomId == room.id) {
                        append(message)
                        if (message.senderName == "daisy") {
                            toolHint = null
                            typingUntil.remove("daisy")
                        }
                        if (type == "message" && message.senderId != meId) {
                            state.api.markRead(room.id, message.id)
                        }
                    }
                }
                "typing" -> {
                    if (inRoom) {
                        val name = event.optString("sender_name")
                        val senderId = if (event.has("user_id")) event.optInt("user_id") else null
                        if (name.isNotEmpty() && senderId != meId &&
                            name != state.me?.displayName
                        ) {
                            typingUntil[name] = System.currentTimeMillis() + 4_000
                        }
                    }
                }
                "tool_hint", "agent_hint", "file_edit" -> {
                    if (inRoom) {
                        val hint = event.optString("content")
                            .ifEmpty { event.optString("hint") }
                        if (hint.isNotEmpty()) {
                            toolHint = hint.take(120)
                            toolHintAt = System.currentTimeMillis()
                        }
                        typingUntil["daisy"] = System.currentTimeMillis() + 15_000
                    }
                }
                "read" -> {
                    if (inRoom) {
                        val reader = event.optInt("user_id")
                        val upTo = event.optInt("message_id")
                        if (reader != meId && reader != 0) {
                            for (i in messages.indices) {
                                val m = messages[i]
                                if (m.senderId == meId && m.id <= upTo &&
                                    reader !in m.readBy
                                ) {
                                    messages[i] = m.copy(
                                        readBy = m.readBy + reader,
                                        readCount = m.readCount + 1,
                                    )
                                }
                            }
                        }
                    }
                }
                "announcement" -> {
                    if (inRoom) {
                        announcementOverride =
                            event.optString("announcement").ifEmpty { null }
                        announcementSeen = true
                        scope.launch { state.refreshRooms() }
                    }
                }
                "room_update" -> {
                    if (inRoom) {
                        event.optString("title").ifEmpty { null }?.let {
                            titleOverride = it
                        }
                        scope.launch { state.refreshRooms() }
                    }
                }
                "member_left" -> {
                    if (inRoom) {
                        scope.launch { state.refreshRooms() }
                        if (event.optInt("user_id") == meId) {
                            notice = "你已不在这个群里"
                            (onLeft ?: onBack)?.invoke()
                        }
                    }
                }
                "presence" -> scope.launch { state.refreshRooms() }
                else -> {
                    // Unknown frame carrying a message: keep the old behavior.
                    val raw: JSONObject? = event.optJSONObject("message")
                    val message = raw?.let {
                        runCatching { GcMessage.fromJson(it) }.getOrNull()
                    }
                    if (message != null && message.roomId == room.id) {
                        append(message)
                        if (message.senderId != meId) {
                            state.api.markRead(room.id, message.id)
                        }
                    }
                }
            }
        }
    }

    // Polling safety net in case the SSE stream drops frames.
    LaunchedEffect(room.id) {
        while (true) {
            delay(8_000)
            catchUp()
        }
    }

    // Expire typing names / tool hints / notices.
    LaunchedEffect(room.id) {
        while (true) {
            delay(1_000)
            val now = System.currentTimeMillis()
            typingUntil.keys.filter { (typingUntil[it] ?: 0L) <= now }
                .forEach { typingUntil.remove(it) }
            if (toolHint != null && now - toolHintAt > 20_000) toolHint = null
        }
    }
    LaunchedEffect(notice) {
        if (notice != null) {
            delay(3_000)
            notice = null
        }
    }

    // Track whether the user is parked at the bottom.
    LaunchedEffect(listState) {
        snapshotFlow { listState.layoutInfo }.collect { info ->
            val total = info.totalItemsCount
            val lastVisible = info.visibleItemsInfo.lastOrNull()?.index ?: -1
            if (total > 0 && lastVisible >= 0) {
                stickBottom = lastVisible >= total - 3
            }
        }
    }

    val lastMessageId = messages.lastOrNull()?.id
    LaunchedEffect(lastMessageId, loaded) {
        if (loaded && messages.isNotEmpty() && stickBottom) {
            listState.animateScrollToItem(messages.size - 1 + headerOffset())
        }
    }

    val onlineCount = liveRoom.members.count { it.online || it.id == meId }
    val lastOwnId = messages.lastOrNull { it.senderId == meId && !it.recalled }?.id
    val typingNames = typingUntil.keys.sorted()
    val mentionMatch = Regex("@([\\w.-]*)$").find(draft)
    val mentionCandidates: List<MentionCandidate> = if (mentionMatch == null) {
        emptyList()
    } else {
        val query = mentionMatch.groupValues[1].lowercase()
        val people = liveRoom.members
            .filter { it.id != meId }
            .filter {
                it.username.lowercase().startsWith(query) ||
                    it.displayName.lowercase().contains(query)
            }
            .map { MentionCandidate(it.username, it.displayName, it) }
            .toMutableList()
        if (!liveRoom.isPrivateAgent && "daisy".startsWith(query)) {
            people.add(0, MentionCandidate("daisy", "daisy"))
        }
        people.take(6)
    }

    Column(modifier = Modifier.fillMaxSize()) {
        // Header
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 8.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (onBack != null) {
                IconButton(onClick = onBack, modifier = Modifier.semantics { contentDescription = "返回" }) {
                    DrawnIcon(DaisyIcon.Back, MaterialTheme.colorScheme.onSurface, size = 24.dp)
                }
            } else {
                Spacer(Modifier.width(8.dp))
            }
            if (liveRoom.isPrivateAgent) {
                DaisyMark(size = 36.dp)
            } else if (liveRoom.kind == "private_dm") {
                val other = liveRoom.members.firstOrNull { it.id != meId }
                Avatar(
                    api = state.api,
                    userId = other?.id ?: 0,
                    hasAvatar = other?.hasAvatar ?: false,
                    colorHex = other?.color,
                    size = 38.dp,
                    refreshKey = other?.avatarUpdatedAt ?: 0L,
                )
            } else {
                GroupAvatar(size = 38.dp)
            }
            Spacer(Modifier.width(10.dp))
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    displayTitle,
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    when {
                        liveRoom.isPrivateAgent -> "和 daisy 私聊"
                        liveRoom.kind == "private_dm" -> {
                            val other = liveRoom.members.firstOrNull { it.id != meId }
                            if (other?.online == true) "在线" else "私聊"
                        }
                        else -> "${liveRoom.members.size} 人 · $onlineCount 人在线 · @daisy 干活"
                    },
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            IconButton(onClick = { searchOpen = true }, modifier = Modifier.semantics { contentDescription = "搜索消息" }) {
                DrawnIcon(
                    DaisyIcon.Search,
                    MaterialTheme.colorScheme.onSurfaceVariant,
                    size = 23.dp,
                )
            }
            if (isGroup) {
                IconButton(
                    onClick = {
                        if (!inviteBusy) {
                            inviteBusy = true
                            scope.launch {
                                try {
                                    inviteCode = state.api.createInvite(room.id)
                                } catch (e: Exception) {
                                    state.errorMessage = e.message
                                } finally {
                                    inviteBusy = false
                                }
                            }
                        }
                    },
                ) {
                    DrawnIcon(DaisyIcon.Ticket, MaterialTheme.colorScheme.primary, size = 24.dp)
                }
                IconButton(onClick = { settingsOpen = true }, modifier = Modifier.semantics { contentDescription = "群设置" }) {
                    DrawnIcon(
                        DaisyIcon.Gear,
                        MaterialTheme.colorScheme.onSurfaceVariant,
                        size = 23.dp,
                    )
                }
            }
        }

        // Announcement banner
        displayAnnouncement?.takeIf { it.isNotBlank() }?.let { announcement ->
            Surface(
                color = MaterialTheme.colorScheme.primaryContainer,
                modifier = Modifier.fillMaxWidth(),
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
                    verticalAlignment = Alignment.Top,
                ) {
                    Text(
                        "公告：",
                        style = MaterialTheme.typography.bodySmall,
                        fontWeight = FontWeight.SemiBold,
                        color = MaterialTheme.colorScheme.onPrimaryContainer,
                    )
                    Text(
                        announcement,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onPrimaryContainer,
                        modifier = Modifier.weight(1f),
                    )
                }
            }
        }

        // Messages
        Box(modifier = Modifier.weight(1f)) {
            if (!loaded) {
                CircularProgressIndicator(
                    modifier = Modifier
                        .align(Alignment.Center)
                        .size(30.dp),
                )
            } else if (messages.isEmpty()) {
                EmptyRoom(isHome = isHome, name = state.me?.displayName ?: "") { suggestion ->
                    sendText(suggestion)
                }
            } else {
                LazyColumn(
                    state = listState,
                    modifier = Modifier.fillMaxSize(),
                    contentPadding = PaddingValues(14.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    if (hasEarlier) {
                        item(key = "load-earlier") {
                            Box(
                                modifier = Modifier.fillMaxWidth(),
                                contentAlignment = Alignment.Center,
                            ) {
                                TextButton(
                                    onClick = { loadEarlier() },
                                    enabled = !loadingEarlier,
                                ) {
                                    if (loadingEarlier) {
                                        CircularProgressIndicator(
                                            modifier = Modifier.size(16.dp),
                                            strokeWidth = 2.dp,
                                        )
                                        Spacer(Modifier.width(8.dp))
                                    }
                                    Text("加载更早的消息")
                                }
                            }
                        }
                    }
                    itemsIndexed(messages, key = { _, m -> m.id }) { index, message ->
                        val prev = messages.getOrNull(index - 1)
                        val showDivider = prev == null ||
                            message.createdAt - prev.createdAt > 600 ||
                            !isSameDay(message.createdAt, prev.createdAt)
                        Column {
                            if (showDivider) {
                                Text(
                                    formatDivider(message.createdAt),
                                    style = MaterialTheme.typography.labelSmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    modifier = Modifier
                                        .align(Alignment.CenterHorizontally)
                                        .padding(vertical = 4.dp),
                                )
                            }
                            val mine = message.senderId == meId
                            val footer = if (mine && message.id == lastOwnId) {
                                val others = (liveRoom.members.size - 1).coerceAtLeast(0)
                                val readByMembers = liveRoom.members.count {
                                    it.id != meId && it.lastReadMessageId >= message.id
                                }
                                val readCount = maxOf(message.readCount, readByMembers)
                                val receipt = when {
                                    liveRoom.isPrivateAgent -> {
                                        if (messages.any {
                                                it.id > message.id &&
                                                    it.senderName == "daisy"
                                            }
                                        ) {
                                            "已读"
                                        } else {
                                            "未读"
                                        }
                                    }
                                    readCount <= 0 -> "未读"
                                    others > 0 && readCount < others -> "$readCount 人已读"
                                    else -> "已读"
                                }
                                "${formatClock(message.createdAt)} · $receipt"
                            } else {
                                formatClock(message.createdAt)
                            }
                            MessageRow(
                                state = state,
                                room = liveRoom,
                                message = message,
                                mine = mine,
                                highlighted = highlightId == message.id,
                                footerText = footer,
                                playingFileId = playingFileId,
                                audioPaused = audioPaused,
                                audioLoadingId = audioLoadingId,
                                onPreview = { preview = it },
                                onReply = { replyTo = it },
                                onReact = { msg, emoji -> react(msg, emoji) },
                                onRecall = { recall(it) },
                                onCopy = { text ->
                                    clipboard.setText(AnnotatedString(text))
                                    notice = "已复制"
                                },
                                onJump = { id -> scope.launch { jumpToMessage(id) } },
                                onAudioToggle = { file -> toggleAudio(file) },
                            )
                        }
                    }
                }
            }
        }

        // Typing / tool hint / notice
        if (typingNames.isNotEmpty() || toolHint != null) {
            Text(
                buildString {
                    if (typingNames.isNotEmpty()) {
                        append(
                            if (typingNames == listOf("daisy")) "daisy 正在输入…"
                            else "${typingNames.joinToString("、")} 正在输入…",
                        )
                    }
                    toolHint?.let { hint ->
                        if (isNotEmpty()) append("  ")
                        append(hint)
                    }
                },
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.padding(horizontal = 16.dp, vertical = 2.dp),
            )
        }
        notice?.let {
            Text(
                it,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier
                    .align(Alignment.CenterHorizontally)
                    .padding(vertical = 2.dp),
            )
        }

        // @ mention candidates
        if (mentionCandidates.isNotEmpty()) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .horizontalScroll(rememberScrollState())
                    .padding(horizontal = 10.dp, vertical = 4.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                mentionCandidates.forEach { candidate ->
                    Surface(
                        shape = RoundedCornerShape(50),
                        color = MaterialTheme.colorScheme.surfaceVariant,
                        modifier = Modifier.clickable {
                            val match = Regex("@([\\w.-]*)$").find(draft)
                            if (match != null) {
                                draft = draft.substring(0, match.range.first) +
                                    "@${candidate.username} "
                            }
                        },
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            if (candidate.username == "daisy") {
                                DaisyMark(size = 20.dp)
                            } else {
                                Avatar(
                                    api = state.api,
                                    userId = candidate.member?.id ?: 0,
                                    hasAvatar = candidate.member?.hasAvatar ?: false,
                                    colorHex = candidate.member?.color,
                                    size = 20.dp,
                                )
                            }
                            Spacer(Modifier.width(6.dp))
                            Text(
                                "${candidate.label} @${candidate.username}",
                                style = MaterialTheme.typography.labelMedium,
                            )
                        }
                    }
                }
            }
        }

        // Reply bar
        replyTo?.let { target ->
            Surface(
                color = MaterialTheme.colorScheme.surfaceVariant,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 10.dp, vertical = 4.dp),
                shape = RoundedCornerShape(12.dp),
            ) {
                Row(
                    modifier = Modifier.padding(start = 12.dp, end = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        "回复 ${target.senderName}：${target.displayText.ifEmpty { target.file?.name ?: "" }}",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f),
                    )
                    IconButton(onClick = { replyTo = null }, modifier = Modifier.size(36.dp)) {
                        DrawnIcon(
                            DaisyIcon.Close,
                            MaterialTheme.colorScheme.onSurfaceVariant,
                            size = 18.dp,
                        )
                    }
                }
            }
        }

        // Recording bar
        if (recording) {
            Row(
                modifier = Modifier.padding(horizontal = 16.dp, vertical = 2.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(
                    modifier = Modifier
                        .size(10.dp)
                        .clip(CircleShape)
                        .background(MaterialTheme.colorScheme.error),
                )
                Spacer(Modifier.width(8.dp))
                Text(
                    "录音中 ${recordSeconds}s · 再点麦克风停止并发送",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.error,
                )
            }
        }

        // Composer
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 8.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            IconButton(onClick = { attachLauncher.launch("*/*") }, modifier = Modifier.semantics { contentDescription = "添加附件" }) {
                DrawnIcon(
                    DaisyIcon.Paperclip,
                    MaterialTheme.colorScheme.onSurfaceVariant,
                    size = 24.dp,
                )
            }
            if (!liveRoom.isPrivateAgent) {
                IconButton(
                    onClick = {
                        onDraftChange(
                            if (draft.isBlank()) "@daisy " else "$draft @daisy ",
                        )
                    },
                ) {
                    DrawnIcon(DaisyIcon.At, MaterialTheme.colorScheme.primary, size = 24.dp)
                }
            }
            IconButton(onClick = { toggleRecording() }, modifier = Modifier.semantics { contentDescription = if (recording) "停止录音并发送" else "语音消息" }) {
                DrawnIcon(
                    DaisyIcon.Mic,
                    if (recording) MaterialTheme.colorScheme.error
                    else MaterialTheme.colorScheme.onSurfaceVariant,
                    size = 24.dp,
                )
            }
            OutlinedTextField(
                value = draft,
                onValueChange = { onDraftChange(it) },
                placeholder = {
                    Text(if (liveRoom.isPrivateAgent) "有问题，随便问" else "发消息… @daisy 干活")
                },
                shape = RoundedCornerShape(22.dp),
                maxLines = 4,
                modifier = Modifier.weight(1f),
            )
            Spacer(Modifier.width(6.dp))
            val canSend = draft.isNotBlank() && !sending
            Box(
                modifier = Modifier
                    .size(48.dp)
                    .clip(CircleShape)
                    .background(
                        if (canSend) MaterialTheme.colorScheme.primary
                        else MaterialTheme.colorScheme.surfaceVariant,
                    )
                    .clickable(enabled = canSend) { sendText(draft) }
                    .semantics { contentDescription = "发送" },
                contentAlignment = Alignment.Center,
            ) {
                if (sending) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(20.dp),
                        color = MaterialTheme.colorScheme.onPrimary,
                        strokeWidth = 2.dp,
                    )
                } else {
                    DrawnIcon(
                        DaisyIcon.Send,
                        if (canSend) MaterialTheme.colorScheme.onPrimary
                        else MaterialTheme.colorScheme.onSurfaceVariant,
                        size = 22.dp,
                    )
                }
            }
        }
    }

    if (showMicRationale) {
        AlertDialog(
            onDismissRequest = { showMicRationale = false },
            title = { Text("需要麦克风权限") },
            text = { Text("语音消息需要用麦克风录音，只在你点录音时使用。") },
            confirmButton = {
                TextButton(
                    onClick = {
                        showMicRationale = false
                        micPermissionLauncher.launch(Manifest.permission.RECORD_AUDIO)
                    },
                ) { Text("去授权") }
            },
            dismissButton = {
                TextButton(onClick = { showMicRationale = false }) { Text("取消") }
            },
        )
    }

    preview?.let { target ->
        PreviewDialog(
            name = target.name,
            loadBytes = target.loadBytes,
            onDismiss = { preview = null },
        )
    }

    if (searchOpen) {
        SearchDialog(
            state = state,
            roomId = room.id,
            onDismiss = { searchOpen = false },
            onPick = { messageId ->
                searchOpen = false
                scope.launch { jumpToMessage(messageId) }
            },
        )
    }

    if (settingsOpen) {
        RoomSettingsDialog(
            state = state,
            room = liveRoom,
            onDismiss = { settingsOpen = false },
            onLeft = {
                settingsOpen = false
                scope.launch { state.refreshRooms() }
                (onLeft ?: onBack)?.invoke()
            },
        )
    }

    inviteCode?.let { code ->
        AlertDialog(
            onDismissRequest = { inviteCode = null },
            title = { Text("邀请码") },
            text = {
                Column {
                    Text("把这个码发给朋友，他们在群聊页点票据图标就能加入。")
                    Spacer(Modifier.height(12.dp))
                    Text(
                        code,
                        style = MaterialTheme.typography.headlineSmall,
                        fontWeight = FontWeight.Bold,
                    )
                }
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        clipboard.setText(
                            AnnotatedString(
                                "${state.api.serverUrl}/#/groupchat 邀请码：$code（7 天内有效）",
                            ),
                        )
                        inviteCode = null
                        notice = "邀请文案已复制"
                    },
                ) { Text("复制邀请文案") }
            },
            dismissButton = {
                TextButton(onClick = { inviteCode = null }) { Text("关闭") }
            },
        )
    }
}

@Composable
private fun SearchDialog(
    state: AppState,
    roomId: Int,
    onDismiss: () -> Unit,
    onPick: (Int) -> Unit,
) {
    var query by remember { mutableStateOf("") }
    var results by remember { mutableStateOf<List<GcMessage>?>(null) }
    var searching by remember { mutableStateOf(false) }

    LaunchedEffect(query) {
        val q = query.trim()
        if (q.isEmpty()) {
            results = null
            searching = false
            return@LaunchedEffect
        }
        searching = true
        delay(300)
        results = runCatching { state.api.search(roomId, q) }.getOrDefault(emptyList())
        searching = false
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("搜索消息") },
        text = {
            Column {
                OutlinedTextField(
                    value = query,
                    onValueChange = { query = it },
                    placeholder = { Text("输入关键词") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
                Spacer(Modifier.height(10.dp))
                when {
                    searching -> Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 20.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        CircularProgressIndicator(modifier = Modifier.size(24.dp))
                    }
                    results == null -> Text(
                        "输入关键词搜索本群消息",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    results!!.isEmpty() -> Text(
                        "没有找到相关消息",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    else -> LazyColumn(modifier = Modifier.heightIn(max = 400.dp)) {
                        items(results!!, key = { it.id }) { message ->
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clickable { onPick(message.id) }
                                    .padding(horizontal = 6.dp, vertical = 8.dp),
                            ) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Text(
                                        message.senderName,
                                        style = MaterialTheme.typography.labelLarge,
                                        fontWeight = FontWeight.SemiBold,
                                        modifier = Modifier.weight(1f),
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                    Text(
                                        formatDivider(message.createdAt),
                                        style = MaterialTheme.typography.labelSmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                }
                                Text(
                                    message.displayText.ifEmpty {
                                        message.file?.name ?: ""
                                    },
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                            HorizontalDivider()
                        }
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text("关闭") }
        },
    )
}

@Composable
private fun RoomSettingsDialog(
    state: AppState,
    room: GcRoom,
    onDismiss: () -> Unit,
    onLeft: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    val clipboard = LocalClipboardManager.current
    val meId = state.me?.id ?: -1
    val isGroup = room.kind == "group"
    val isOwner = room.myRole == "owner" ||
        room.members.firstOrNull { it.id == meId }?.role == "owner"

    var title by remember(room.id) { mutableStateOf(room.title) }
    var announcement by remember(room.id) { mutableStateOf(room.announcement ?: "") }
    var inviteCode by remember(room.id) { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var copied by remember { mutableStateOf(false) }
    var confirmLeave by remember { mutableStateOf(false) }
    var confirmMember by remember { mutableStateOf<GcMember?>(null) }
    var confirmKind by remember { mutableStateOf("") } // "kick" | "transfer"

    fun run(action: suspend () -> Unit) {
        if (busy) return
        busy = true
        error = null
        scope.launch {
            try {
                action()
                state.refreshRooms()
            } catch (e: Exception) {
                error = e.message ?: "操作失败"
            } finally {
                busy = false
            }
        }
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(if (isGroup) "群设置" else room.title) },
        text = {
            Column(
                modifier = Modifier
                    .heightIn(max = 560.dp)
                    .verticalScroll(rememberScrollState()),
            ) {
                error?.let {
                    Text(
                        it,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.error,
                    )
                    Spacer(Modifier.height(10.dp))
                }

                if (isGroup && isOwner) {
                    Text(
                        "群名称",
                        style = MaterialTheme.typography.labelLarge,
                        fontWeight = FontWeight.SemiBold,
                    )
                    Spacer(Modifier.height(6.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        OutlinedTextField(
                            value = title,
                            onValueChange = { title = it },
                            singleLine = true,
                            modifier = Modifier.weight(1f),
                        )
                        Spacer(Modifier.width(8.dp))
                        TextButton(
                            onClick = {
                                run { state.api.renameRoom(room.id, title.trim()) }
                            },
                            enabled = !busy && title.isNotBlank() &&
                                title.trim() != room.title,
                        ) { Text("保存") }
                    }
                    Spacer(Modifier.height(14.dp))
                    Text(
                        "群公告",
                        style = MaterialTheme.typography.labelLarge,
                        fontWeight = FontWeight.SemiBold,
                    )
                    Spacer(Modifier.height(6.dp))
                    OutlinedTextField(
                        value = announcement,
                        onValueChange = { announcement = it },
                        placeholder = { Text("写一条群公告…") },
                        minLines = 2,
                        maxLines = 4,
                        modifier = Modifier.fillMaxWidth(),
                    )
                    TextButton(
                        onClick = {
                            run {
                                state.api.setAnnouncement(room.id, announcement.trim())
                            }
                        },
                        enabled = !busy &&
                            announcement.trim() != (room.announcement ?: ""),
                        modifier = Modifier.align(Alignment.End),
                    ) { Text("保存公告") }
                    Spacer(Modifier.height(8.dp))
                }

                if (isGroup) {
                    Text(
                        "邀请",
                        style = MaterialTheme.typography.labelLarge,
                        fontWeight = FontWeight.SemiBold,
                    )
                    Spacer(Modifier.height(6.dp))
                    val code = inviteCode
                    if (code == null) {
                        OutlinedButton(
                            onClick = {
                                run { inviteCode = state.api.createInvite(room.id) }
                            },
                            enabled = !busy,
                        ) {
                            DrawnIcon(
                                DaisyIcon.Ticket,
                                MaterialTheme.colorScheme.primary,
                                size = 18.dp,
                            )
                            Spacer(Modifier.width(8.dp))
                            Text("生成邀请码")
                        }
                    } else {
                        Surface(
                            shape = RoundedCornerShape(12.dp),
                            color = MaterialTheme.colorScheme.surfaceVariant,
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            Text(
                                code,
                                style = MaterialTheme.typography.titleMedium,
                                fontWeight = FontWeight.Bold,
                                modifier = Modifier.padding(
                                    horizontal = 14.dp,
                                    vertical = 10.dp,
                                ),
                            )
                        }
                        Spacer(Modifier.height(6.dp))
                        OutlinedButton(
                            onClick = {
                                clipboard.setText(
                                    AnnotatedString(
                                        "${state.api.serverUrl}/#/groupchat " +
                                            "邀请码：$code（7 天内有效）",
                                    ),
                                )
                                copied = true
                            },
                        ) {
                            DrawnIcon(
                                DaisyIcon.Copy,
                                MaterialTheme.colorScheme.primary,
                                size = 18.dp,
                            )
                            Spacer(Modifier.width(8.dp))
                            Text(if (copied) "已复制邀请文案" else "复制邀请文案")
                        }
                    }
                    Text(
                        "朋友在群聊页点票据图标，输入邀请码即可加入（7 天内有效）。",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(top = 6.dp),
                    )
                    Spacer(Modifier.height(16.dp))
                }

                Text(
                    "成员（${room.members.size}）",
                    style = MaterialTheme.typography.labelLarge,
                    fontWeight = FontWeight.SemiBold,
                )
                Spacer(Modifier.height(6.dp))
                room.members.forEach { member ->
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Box {
                            Avatar(
                                api = state.api,
                                userId = member.id,
                                hasAvatar = member.hasAvatar,
                                colorHex = member.color,
                                size = 38.dp,
                                refreshKey = member.avatarUpdatedAt,
                            )
                            Box(
                                modifier = Modifier
                                    .align(Alignment.BottomEnd)
                                    .size(11.dp)
                                    .clip(CircleShape)
                                    .background(
                                        if (member.online || member.id == meId) {
                                            Color(0xFF22C55E)
                                        } else {
                                            MaterialTheme.colorScheme.outline
                                        },
                                    )
                                    .border(
                                        2.dp,
                                        MaterialTheme.colorScheme.surface,
                                        CircleShape,
                                    ),
                            )
                        }
                        Spacer(Modifier.width(10.dp))
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                if (member.id == meId) {
                                    "${member.displayName}（你）"
                                } else {
                                    member.displayName
                                },
                                style = MaterialTheme.typography.bodyMedium,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Text(
                                "@${member.username}" +
                                    if (member.online || member.id == meId) {
                                        " · 在线"
                                    } else {
                                        " · 离线"
                                    },
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 1,
                            )
                        }
                        if (member.role == "owner") {
                            Surface(
                                shape = RoundedCornerShape(50),
                                color = MaterialTheme.colorScheme.primaryContainer,
                            ) {
                                Text(
                                    "群主",
                                    style = MaterialTheme.typography.labelSmall,
                                    color = MaterialTheme.colorScheme.onPrimaryContainer,
                                    modifier = Modifier.padding(
                                        horizontal = 8.dp,
                                        vertical = 3.dp,
                                    ),
                                )
                            }
                        }
                        if (isGroup && isOwner && member.id != meId) {
                            TextButton(
                                onClick = {
                                    confirmKind = "transfer"
                                    confirmMember = member
                                },
                                enabled = !busy,
                            ) { Text("转让") }
                            TextButton(
                                onClick = {
                                    confirmKind = "kick"
                                    confirmMember = member
                                },
                                enabled = !busy,
                            ) {
                                Text(
                                    "踢出",
                                    color = MaterialTheme.colorScheme.error,
                                )
                            }
                        }
                    }
                }

                if (isGroup) {
                    Spacer(Modifier.height(16.dp))
                    HorizontalDivider()
                    Spacer(Modifier.height(8.dp))
                    TextButton(
                        onClick = { confirmLeave = true },
                        enabled = !busy,
                    ) {
                        DrawnIcon(
                            DaisyIcon.Logout,
                            MaterialTheme.colorScheme.error,
                            size = 18.dp,
                        )
                        Spacer(Modifier.width(8.dp))
                        Text("退出群聊", color = MaterialTheme.colorScheme.error)
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text("关闭") }
        },
    )

    confirmMember?.let { member ->
        val isKick = confirmKind == "kick"
        AlertDialog(
            onDismissRequest = { confirmMember = null },
            title = { Text(if (isKick) "踢出成员" else "转让群主") },
            text = {
                Text(
                    if (isKick) {
                        "确定把 ${member.displayName} 移出群聊吗？"
                    } else {
                        "确定把群主转让给 ${member.displayName} 吗？你将变为普通成员。"
                    },
                )
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        confirmMember = null
                        run {
                            if (isKick) {
                                state.api.kick(room.id, member.id)
                            } else {
                                state.api.transfer(room.id, member.id)
                            }
                        }
                    },
                ) {
                    Text(
                        if (isKick) "踢出" else "转让",
                        color = if (isKick) {
                            MaterialTheme.colorScheme.error
                        } else {
                            MaterialTheme.colorScheme.primary
                        },
                    )
                }
            },
            dismissButton = {
                TextButton(onClick = { confirmMember = null }) { Text("取消") }
            },
        )
    }

    if (confirmLeave) {
        AlertDialog(
            onDismissRequest = { confirmLeave = false },
            title = { Text("退出群聊") },
            text = { Text("退出后将不再收到这个群的消息，确定退出吗？") },
            confirmButton = {
                TextButton(
                    onClick = {
                        confirmLeave = false
                        if (!busy) {
                            busy = true
                            scope.launch {
                                try {
                                    state.api.leaveRoom(room.id)
                                    onLeft()
                                } catch (e: Exception) {
                                    error = e.message ?: "退出失败"
                                } finally {
                                    busy = false
                                }
                            }
                        }
                    },
                ) {
                    Text("退出", color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = {
                TextButton(onClick = { confirmLeave = false }) { Text("取消") }
            },
        )
    }
}

@Composable
private fun EmptyRoom(isHome: Boolean, name: String, onSuggestion: (String) -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(28.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        DaisyMark(size = 72.dp)
        Spacer(Modifier.height(16.dp))
        Text(
            if (isHome) "你好，$name" else "发第一条消息吧",
            style = MaterialTheme.typography.titleLarge,
            fontWeight = FontWeight.Bold,
        )
        Spacer(Modifier.height(6.dp))
        Text(
            if (isHome) "今天想完成什么？" else "群里 @daisy 我才会干活",
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        if (isHome) {
            Spacer(Modifier.height(22.dp))
            listOf("帮我做一个网页", "查一下今天的新闻", "记住我喜欢喝美式").forEach { s ->
                Surface(
                    shape = RoundedCornerShape(50),
                    color = MaterialTheme.colorScheme.primaryContainer,
                    modifier = Modifier
                        .padding(vertical = 4.dp)
                        .clickable { onSuggestion(s) },
                ) {
                    Text(
                        s,
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onPrimaryContainer,
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 9.dp),
                    )
                }
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class, ExperimentalLayoutApi::class)
@Composable
private fun MessageRow(
    state: AppState,
    room: GcRoom,
    message: GcMessage,
    mine: Boolean,
    highlighted: Boolean,
    footerText: String,
    playingFileId: Int?,
    audioPaused: Boolean,
    audioLoadingId: Int?,
    onPreview: (PreviewTarget) -> Unit,
    onReply: (GcMessage) -> Unit,
    onReact: (GcMessage, String) -> Unit,
    onRecall: (GcMessage) -> Unit,
    onCopy: (String) -> Unit,
    onJump: (Int) -> Unit,
    onAudioToggle: (GcFile) -> Unit,
) {
    val member = room.members.firstOrNull { it.id == message.senderId }
    var menuOpen by remember(message.id) { mutableStateOf(false) }
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(
                if (highlighted) {
                    MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.55f)
                } else {
                    Color.Transparent
                },
            )
            .padding(horizontal = 4.dp, vertical = 2.dp),
        horizontalArrangement = if (mine) Arrangement.End else Arrangement.Start,
    ) {
        if (!mine) {
            if (message.senderName == "daisy") {
                DaisyMark(size = 32.dp)
            } else {
                Avatar(
                    api = state.api,
                    userId = message.senderId,
                    hasAvatar = member?.hasAvatar ?: false,
                    colorHex = member?.color,
                    size = 32.dp,
                    refreshKey = member?.avatarUpdatedAt ?: 0L,
                )
            }
            Spacer(Modifier.width(8.dp))
        }
        Box {
            Column(
                modifier = Modifier
                    .widthIn(max = 320.dp)
                    .then(
                        if (!message.recalled) {
                            Modifier.combinedClickable(
                                onClick = {},
                                onLongClick = { menuOpen = true },
                            )
                        } else {
                            Modifier
                        },
                    ),
                horizontalAlignment = if (mine) Alignment.End else Alignment.Start,
            ) {
                if (!mine) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            message.senderName,
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        if (member?.role == "owner") {
                            Spacer(Modifier.width(6.dp))
                            Surface(
                                shape = RoundedCornerShape(50),
                                color = MaterialTheme.colorScheme.surfaceVariant,
                            ) {
                                Text(
                                    "群主",
                                    style = MaterialTheme.typography.labelSmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    modifier = Modifier.padding(
                                        horizontal = 6.dp,
                                        vertical = 1.dp,
                                    ),
                                )
                            }
                        }
                    }
                    Spacer(Modifier.height(3.dp))
                }
                if (message.recalled) {
                    Text(
                        "消息已撤回",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                } else {
                    message.replyTo?.let { reply ->
                        Surface(
                            shape = RoundedCornerShape(10.dp),
                            color = MaterialTheme.colorScheme.surfaceVariant,
                            modifier = Modifier
                                .padding(bottom = 4.dp)
                                .clickable { onJump(reply.id) },
                        ) {
                            Text(
                                "${reply.senderName}：${reply.content}",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.padding(
                                    horizontal = 10.dp,
                                    vertical = 6.dp,
                                ),
                            )
                        }
                    }
                    if (message.displayText.isNotEmpty()) {
                        Surface(
                            shape = RoundedCornerShape(
                                topStart = 18.dp, topEnd = 18.dp,
                                bottomStart = if (mine) 18.dp else 6.dp,
                                bottomEnd = if (mine) 6.dp else 18.dp,
                            ),
                            color = if (mine) {
                                MaterialTheme.colorScheme.primary
                            } else {
                                MaterialTheme.colorScheme.surfaceVariant
                            },
                        ) {
                            Text(
                                message.displayText,
                                style = MaterialTheme.typography.bodyMedium,
                                color = if (mine) {
                                    MaterialTheme.colorScheme.onPrimary
                                } else {
                                    MaterialTheme.colorScheme.onSurface
                                },
                                modifier = Modifier.padding(
                                    horizontal = 13.dp,
                                    vertical = 9.dp,
                                ),
                            )
                        }
                    }
                    // HTML previews render inline; other previews open fullscreen.
                    message.previewLinks.forEach { link ->
                        Spacer(Modifier.height(6.dp))
                        if (link.isHtml) {
                            InlineHtmlCard(
                                name = link.name,
                                loadBytes = { state.api.previewBytes(link.path) },
                                onExpand = {
                                    onPreview(
                                        PreviewTarget(link.name) {
                                            state.api.previewBytes(link.path)
                                        },
                                    )
                                },
                            )
                        } else {
                            PreviewChip(
                                icon = if (link.isImage) DaisyIcon.Image else DaisyIcon.Doc,
                                label = link.name,
                            ) {
                                onPreview(
                                    PreviewTarget(link.name) {
                                        state.api.previewBytes(link.path)
                                    },
                                )
                            }
                        }
                    }
                    message.file?.let { file ->
                        Spacer(Modifier.height(6.dp))
                        when {
                            file.isImage -> ImageAttachment(state, file.id, file.name) {
                                onPreview(
                                    PreviewTarget(file.name) {
                                        state.api.fileBytes(file.id)
                                    },
                                )
                            }
                            file.isAudio -> AudioAttachment(
                                file = file,
                                isPlaying = playingFileId == file.id && !audioPaused,
                                isPaused = playingFileId == file.id && audioPaused,
                                isLoading = audioLoadingId == file.id,
                                onToggle = { onAudioToggle(file) },
                            )
                            else -> PreviewChip(
                                icon = DaisyIcon.Doc,
                                label = "${file.name} · ${formatBytes(file.size)}",
                            ) {
                                onPreview(
                                    PreviewTarget(file.name) {
                                        state.api.fileBytes(file.id)
                                    },
                                )
                            }
                        }
                    }
                    if (message.reactions.isNotEmpty()) {
                        Spacer(Modifier.height(5.dp))
                        FlowRow(
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                            verticalArrangement = Arrangement.spacedBy(4.dp),
                        ) {
                            message.reactions.forEach { reaction ->
                                val reactedByMe =
                                    state.me?.id != null && state.me!!.id in reaction.users
                                Surface(
                                    shape = RoundedCornerShape(50),
                                    color = if (reactedByMe) {
                                        MaterialTheme.colorScheme.primaryContainer
                                    } else {
                                        MaterialTheme.colorScheme.surface
                                    },
                                    tonalElevation = 1.dp,
                                    modifier = Modifier
                                        .border(
                                            1.dp,
                                            if (reactedByMe) {
                                                MaterialTheme.colorScheme.primary
                                            } else {
                                                MaterialTheme.colorScheme.outlineVariant
                                            },
                                            RoundedCornerShape(50),
                                        )
                                        .clickable { onReact(message, reaction.emoji) },
                                ) {
                                    Text(
                                        "${reaction.emoji} ${reaction.count}",
                                        style = MaterialTheme.typography.labelMedium,
                                        modifier = Modifier.padding(
                                            horizontal = 9.dp,
                                            vertical = 4.dp,
                                        ),
                                    )
                                }
                            }
                        }
                    }
                }
                Spacer(Modifier.height(3.dp))
                Text(
                    footerText,
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }

            // Long-press menu: reactions + reply / copy / recall.
            DropdownMenu(
                expanded = menuOpen,
                onDismissRequest = { menuOpen = false },
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
                    horizontalArrangement = Arrangement.spacedBy(2.dp),
                ) {
                    REACTION_EMOJIS.forEach { emoji ->
                        Box(
                            modifier = Modifier
                                .size(40.dp)
                                .clip(CircleShape)
                                .clickable {
                                    menuOpen = false
                                    onReact(message, emoji)
                                },
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(emoji, style = MaterialTheme.typography.titleMedium)
                        }
                    }
                }
                HorizontalDivider()
                DropdownMenuItem(
                    text = { Text("引用回复") },
                    onClick = {
                        menuOpen = false
                        onReply(message)
                    },
                )
                DropdownMenuItem(
                    text = { Text("复制") },
                    onClick = {
                        menuOpen = false
                        onCopy(
                            message.displayText.ifEmpty { message.file?.name ?: "" },
                        )
                    },
                )
                if (mine) {
                    DropdownMenuItem(
                        text = {
                            Text("撤回", color = MaterialTheme.colorScheme.error)
                        },
                        onClick = {
                            menuOpen = false
                            onRecall(message)
                        },
                    )
                }
            }
        }
    }
}

@Composable
private fun AudioAttachment(
    file: GcFile,
    isPlaying: Boolean,
    isPaused: Boolean,
    isLoading: Boolean,
    onToggle: () -> Unit,
) {
    val isVoice = file.name.startsWith("voice-")
    Surface(
        shape = RoundedCornerShape(14.dp),
        color = MaterialTheme.colorScheme.surface,
        tonalElevation = 1.dp,
        modifier = Modifier.clickable { onToggle() },
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(
                modifier = Modifier
                    .size(38.dp)
                    .clip(CircleShape)
                    .background(MaterialTheme.colorScheme.primary),
                contentAlignment = Alignment.Center,
            ) {
                if (isLoading) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(18.dp),
                        color = MaterialTheme.colorScheme.onPrimary,
                        strokeWidth = 2.dp,
                    )
                } else {
                    DrawnIcon(
                        if (isPlaying) DaisyIcon.Pause else DaisyIcon.Play,
                        MaterialTheme.colorScheme.onPrimary,
                        size = 20.dp,
                    )
                }
            }
            Spacer(Modifier.width(10.dp))
            Column(modifier = Modifier.widthIn(max = 200.dp)) {
                Text(
                    if (isVoice) "语音消息" else file.name,
                    style = MaterialTheme.typography.labelLarge,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    when {
                        isPlaying -> "播放中 · 点按暂停"
                        isPaused -> "已暂停 · 点按继续"
                        else -> formatBytes(file.size)
                    },
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            Spacer(Modifier.width(6.dp))
            DrawnIcon(
                DaisyIcon.Mic,
                MaterialTheme.colorScheme.onSurfaceVariant,
                size = 18.dp,
            )
        }
    }
}

@Composable
private fun PreviewChip(icon: DaisyIcon, label: String, onClick: () -> Unit) {
    Surface(
        shape = RoundedCornerShape(14.dp),
        color = MaterialTheme.colorScheme.surface,
        tonalElevation = 1.dp,
        modifier = Modifier.clickable { onClick() },
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 9.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            DrawnIcon(icon, MaterialTheme.colorScheme.primary, size = 18.dp)
            Spacer(Modifier.width(8.dp))
            Text(
                label,
                style = MaterialTheme.typography.labelLarge,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.widthIn(max = 220.dp),
            )
            Spacer(Modifier.width(6.dp))
            DrawnIcon(DaisyIcon.Eye, MaterialTheme.colorScheme.onSurfaceVariant, size = 16.dp)
        }
    }
}

@Composable
private fun ImageAttachment(
    state: AppState,
    fileId: Int,
    name: String,
    onClick: () -> Unit,
) {
    var bitmap by remember(fileId) { mutableStateOf<android.graphics.Bitmap?>(null) }
    var failed by remember(fileId) { mutableStateOf(false) }
    LaunchedEffect(fileId) {
        try {
            bitmap = decodeBitmap(state.api.fileBytes(fileId))
            if (bitmap == null) failed = true
        } catch (_: Exception) {
            failed = true
        }
    }
    val bmp = bitmap
    when {
        bmp != null -> Image(
            bitmap = bmp.asImageBitmap(),
            contentDescription = name,
            modifier = Modifier
                .widthIn(max = 260.dp)
                .heightIn(max = 300.dp)
                .clip(RoundedCornerShape(16.dp))
                .clickable { onClick() },
            contentScale = ContentScale.Fit,
        )
        failed -> PreviewChip(DaisyIcon.Image, name, onClick)
        else -> Box(
            modifier = Modifier
                .size(width = 180.dp, height = 120.dp)
                .clip(RoundedCornerShape(16.dp))
                .background(MaterialTheme.colorScheme.surfaceVariant),
            contentAlignment = Alignment.Center,
        ) {
            CircularProgressIndicator(modifier = Modifier.size(24.dp))
        }
    }
}

// -- time formatting ----------------------------------------------------------

private fun isSameDay(epochA: Double, epochB: Double): Boolean {
    val a = Calendar.getInstance().apply { timeInMillis = (epochA * 1000).toLong() }
    val b = Calendar.getInstance().apply { timeInMillis = (epochB * 1000).toLong() }
    return a.get(Calendar.YEAR) == b.get(Calendar.YEAR) &&
        a.get(Calendar.DAY_OF_YEAR) == b.get(Calendar.DAY_OF_YEAR)
}

private fun formatClock(epochSeconds: Double): String =
    SimpleDateFormat("HH:mm", Locale.getDefault())
        .format(Date((epochSeconds * 1000).toLong()))

private fun formatDivider(epochSeconds: Double): String {
    val date = Date((epochSeconds * 1000).toLong())
    val now = System.currentTimeMillis() / 1000.0
    return when {
        isSameDay(epochSeconds, now) -> formatClock(epochSeconds)
        isSameDay(epochSeconds, now - 86_400) -> "昨天 ${formatClock(epochSeconds)}"
        else -> SimpleDateFormat("M月d日 HH:mm", Locale.getDefault()).format(date)
    }
}
