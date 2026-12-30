package com.daisy.app.ui

import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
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
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.daisy.app.AppState
import com.daisy.app.GcMessage
import com.daisy.app.GcRoom
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.json.JSONObject

private data class PreviewTarget(val name: String, val loadBytes: suspend () -> ByteArray)

@Composable
fun RoomScreen(
    state: AppState,
    room: GcRoom,
    isHome: Boolean = false,
    onBack: (() -> Unit)? = null,
) {
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val messages = remember(room.id) { mutableStateListOf<GcMessage>() }
    var draft by remember(room.id) { mutableStateOf("") }
    var sending by remember { mutableStateOf(false) }
    var loaded by remember(room.id) { mutableStateOf(false) }
    var preview by remember { mutableStateOf<PreviewTarget?>(null) }
    var inviteCode by remember { mutableStateOf<String?>(null) }
    var inviteBusy by remember { mutableStateOf(false) }
    val listState = rememberLazyListState()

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
        runCatching { state.api.messages(room.id, after) }
            .getOrDefault(emptyList())
            .forEach { append(it) }
    }

    // Initial load + mark read.
    LaunchedEffect(room.id) {
        val initial = runCatching { state.api.messages(room.id) }.getOrDefault(emptyList())
        messages.clear()
        messages.addAll(initial.sortedBy { it.id })
        loaded = true
        state.api.markRead(room.id)
        state.refreshRooms()
    }

    // Realtime via SSE.
    LaunchedEffect(room.id) {
        state.events.collect { event ->
            val raw: JSONObject? = event.optJSONObject("message")
            if (raw != null) {
                val message = runCatching { GcMessage.fromJson(raw) }.getOrNull()
                if (message != null && message.roomId == room.id) {
                    append(message)
                    state.api.markRead(room.id)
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

    LaunchedEffect(messages.size) {
        if (messages.isNotEmpty()) {
            listState.animateScrollToItem(messages.size - 1)
        }
    }

    fun sendText(text: String) {
        val content = text.trim()
        if (content.isEmpty() || sending) return
        sending = true
        scope.launch {
            try {
                val message = state.api.send(room.id, content)
                draft = ""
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
                val bytes = resolver.openInputStream(uri)?.use { it.readBytes() }
                    ?: throw IllegalStateException("读不到这个文件")
                append(state.api.uploadFile(room.id, bytes, filename, mime))
            } catch (e: Exception) {
                state.errorMessage = e.message
            }
        }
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
                IconButton(onClick = onBack) {
                    DrawnIcon(DaisyIcon.Back, MaterialTheme.colorScheme.onSurface, size = 24.dp)
                }
            } else {
                Spacer(Modifier.width(8.dp))
            }
            if (room.isPrivateAgent) {
                DaisyMark(size = 36.dp)
            } else {
                GroupAvatar(size = 38.dp)
            }
            Spacer(Modifier.width(10.dp))
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    room.title,
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                )
                Text(
                    when {
                        room.isPrivateAgent -> "和 daisy 私聊"
                        room.kind == "private_dm" -> "私聊"
                        else -> "${room.members.size} 人 · @daisy 干活"
                    },
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            if (!room.isPrivateAgent && room.kind == "group") {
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
                    contentPadding = androidx.compose.foundation.layout.PaddingValues(14.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    items(messages, key = { it.id }) { message ->
                        MessageRow(
                            state = state,
                            room = room,
                            message = message,
                            mine = message.senderId == state.me?.id,
                            onPreview = { preview = it },
                        )
                    }
                }
            }
        }

        // Composer
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 8.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            IconButton(onClick = { attachLauncher.launch("*/*") }) {
                DrawnIcon(
                    DaisyIcon.Paperclip,
                    MaterialTheme.colorScheme.onSurfaceVariant,
                    size = 24.dp,
                )
            }
            if (!room.isPrivateAgent) {
                IconButton(
                    onClick = {
                        draft = if (draft.isBlank()) "@daisy " else "$draft @daisy "
                    },
                ) {
                    DrawnIcon(DaisyIcon.At, MaterialTheme.colorScheme.primary, size = 24.dp)
                }
            }
            OutlinedTextField(
                value = draft,
                onValueChange = { draft = it },
                placeholder = {
                    Text(if (room.isPrivateAgent) "有问题，随便问" else "发消息… @daisy 干活")
                },
                shape = RoundedCornerShape(22.dp),
                maxLines = 4,
                modifier = Modifier.weight(1f),
            )
            Spacer(Modifier.width(6.dp))
            val canSend = draft.isNotBlank() && !sending
            Box(
                modifier = Modifier
                    .size(44.dp)
                    .clip(CircleShape)
                    .background(
                        if (canSend) MaterialTheme.colorScheme.primary
                        else MaterialTheme.colorScheme.surfaceVariant,
                    )
                    .clickable(enabled = canSend) { sendText(draft) },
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

    preview?.let { target ->
        PreviewDialog(
            name = target.name,
            loadBytes = target.loadBytes,
            onDismiss = { preview = null },
        )
    }

    inviteCode?.let { code ->
        val clipboard = LocalClipboardManager.current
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
                        clipboard.setText(AnnotatedString(code))
                        inviteCode = null
                    },
                ) { Text("复制") }
            },
            dismissButton = {
                TextButton(onClick = { inviteCode = null }) { Text("关闭") }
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

@Composable
private fun MessageRow(
    state: AppState,
    room: GcRoom,
    message: GcMessage,
    mine: Boolean,
    onPreview: (PreviewTarget) -> Unit,
) {
    val member = room.members.firstOrNull { it.id == message.senderId }
    Row(
        modifier = Modifier.fillMaxWidth(),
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
                )
            }
            Spacer(Modifier.width(8.dp))
        }
        Column(
            modifier = Modifier.widthIn(max = 320.dp),
            horizontalAlignment = if (mine) Alignment.End else Alignment.Start,
        ) {
            if (!mine) {
                Text(
                    message.senderName,
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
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
                        modifier = Modifier.padding(bottom = 4.dp),
                    ) {
                        Text(
                            "${reply.senderName}：${reply.content}",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 2,
                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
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
                        color = if (mine) MaterialTheme.colorScheme.primary
                        else MaterialTheme.colorScheme.surfaceVariant,
                    ) {
                        Text(
                            message.displayText,
                            style = MaterialTheme.typography.bodyMedium,
                            color = if (mine) MaterialTheme.colorScheme.onPrimary
                            else MaterialTheme.colorScheme.onSurface,
                            modifier = Modifier.padding(horizontal = 13.dp, vertical = 9.dp),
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
                                PreviewTarget(link.name) { state.api.previewBytes(link.path) },
                            )
                        }
                    }
                }
                message.file?.let { file ->
                    Spacer(Modifier.height(6.dp))
                    if (file.isImage) {
                        ImageAttachment(state, file.id, file.name) {
                            onPreview(
                                PreviewTarget(file.name) { state.api.fileBytes(file.id) },
                            )
                        }
                    } else {
                        PreviewChip(
                            icon = DaisyIcon.Doc,
                            label = "${file.name} · ${formatBytes(file.size)}",
                        ) {
                            onPreview(
                                PreviewTarget(file.name) { state.api.fileBytes(file.id) },
                            )
                        }
                    }
                }
            }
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
