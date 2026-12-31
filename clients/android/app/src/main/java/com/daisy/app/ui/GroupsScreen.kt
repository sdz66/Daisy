package com.daisy.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.daisy.app.AppState
import com.daisy.app.GcRoom
import com.daisy.app.GcUser
import kotlinx.coroutines.launch

@Composable
fun GroupsScreen(state: AppState, onOpenRoom: (GcRoom) -> Unit) {
    val scope = rememberCoroutineScope()
    var filter by remember { mutableStateOf("") }
    var showCreate by remember { mutableStateOf(false) }
    var showDm by remember { mutableStateOf(false) }
    var showJoin by remember { mutableStateOf(false) }
    var newTitle by remember { mutableStateOf("") }
    var joinCode by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }

    val rooms = state.groupRooms.filter {
        filter.isBlank() || it.title.contains(filter, ignoreCase = true)
    }

    Column(modifier = Modifier.fillMaxSize()) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(start = 20.dp, end = 8.dp, top = 14.dp, bottom = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                "群聊",
                style = MaterialTheme.typography.headlineSmall,
                fontWeight = FontWeight.Bold,
                modifier = Modifier.weight(1f),
            )
            IconButton(onClick = { showDm = true }, modifier = Modifier.semantics { contentDescription = "悄悄话" }) {
                DrawnIcon(DaisyIcon.Person, MaterialTheme.colorScheme.primary, size = 25.dp)
            }
            IconButton(onClick = { showJoin = true }, modifier = Modifier.semantics { contentDescription = "邀请码加入" }) {
                DrawnIcon(DaisyIcon.Ticket, MaterialTheme.colorScheme.primary, size = 25.dp)
            }
            IconButton(onClick = { showCreate = true }, modifier = Modifier.semantics { contentDescription = "建群" }) {
                Box(
                    modifier = Modifier
                        .size(34.dp)
                        .backgroundCircle(),
                    contentAlignment = Alignment.Center,
                ) {
                    DrawnIcon(DaisyIcon.Plus, MaterialTheme.colorScheme.onPrimary, size = 20.dp)
                }
            }
        }

        OutlinedTextField(
            value = filter,
            onValueChange = { filter = it },
            placeholder = { Text("搜索聊天") },
            leadingIcon = {
                DrawnIcon(DaisyIcon.Search, MaterialTheme.colorScheme.onSurfaceVariant, size = 20.dp)
            },
            singleLine = true,
            shape = RoundedCornerShape(50),
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 6.dp),
        )

        if (rooms.isEmpty()) {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(28.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center,
            ) {
                DrawnIcon(
                    DaisyIcon.People,
                    MaterialTheme.colorScheme.onSurfaceVariant,
                    size = 56.dp,
                )
                Spacer(Modifier.height(14.dp))
                Text(
                    if (filter.isBlank()) "还没有群聊" else "没搜到这个群",
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.SemiBold,
                )
                Spacer(Modifier.height(6.dp))
                Text(
                    "点右上角建群，或用邀请码加入朋友的群。",
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        } else {
            LazyColumn(
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(vertical = 6.dp),
            ) {
                items(rooms, key = { it.id }) { room ->
                    RoomRow(room) { onOpenRoom(room) }
                }
            }
        }
    }

    if (showCreate) {
        AlertDialog(
            onDismissRequest = { showCreate = false },
            title = { Text("建群") },
            text = {
                OutlinedTextField(
                    value = newTitle,
                    onValueChange = { newTitle = it },
                    label = { Text("群名") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
            },
            confirmButton = {
                TextButton(
                    enabled = newTitle.isNotBlank() && !busy,
                    onClick = {
                        busy = true
                        scope.launch {
                            try {
                                val roomId = state.api.createRoom(newTitle.trim())
                                newTitle = ""
                                showCreate = false
                                state.refreshRooms()
                                state.rooms.firstOrNull { it.id == roomId }
                                    ?.let { onOpenRoom(it) }
                            } catch (e: Exception) {
                                state.errorMessage = e.message
                            } finally {
                                busy = false
                            }
                        }
                    },
                ) { Text("创建") }
            },
            dismissButton = {
                TextButton(onClick = { showCreate = false }) { Text("取消") }
            },
        )
    }

    if (showJoin) {
        AlertDialog(
            onDismissRequest = { showJoin = false },
            title = { Text("邀请码加入") },
            text = {
                OutlinedTextField(
                    value = joinCode,
                    onValueChange = { joinCode = it },
                    label = { Text("邀请码") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
            },
            confirmButton = {
                TextButton(
                    enabled = joinCode.isNotBlank() && !busy,
                    onClick = {
                        busy = true
                        scope.launch {
                            try {
                                val roomId = state.api.joinRoom(joinCode.trim())
                                joinCode = ""
                                showJoin = false
                                state.refreshRooms()
                                state.rooms.firstOrNull { it.id == roomId }
                                    ?.let { onOpenRoom(it) }
                            } catch (e: Exception) {
                                state.errorMessage = e.message
                            } finally {
                                busy = false
                            }
                        }
                    },
                ) { Text("加入") }
            },
            dismissButton = {
                TextButton(onClick = { showJoin = false }) { Text("取消") }
            },
        )
    }
    if (showDm) {
        var users by remember { mutableStateOf<List<GcUser>?>(null) }
        var query by remember { mutableStateOf("") }
        androidx.compose.runtime.LaunchedEffect(Unit) {
            users = runCatching { state.api.users() }.getOrDefault(emptyList())
                .filter { it.id != state.me?.id }
        }
        AlertDialog(
            onDismissRequest = { showDm = false },
            title = { Text("悄悄话") },
            text = {
                Column {
                    OutlinedTextField(
                        value = query,
                        onValueChange = { query = it },
                        placeholder = { Text("搜索用户") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                    )
                    Spacer(Modifier.height(10.dp))
                    val list = users
                    when {
                        list == null -> Text("加载中…", color = MaterialTheme.colorScheme.onSurfaceVariant)
                        list.isEmpty() -> Text(
                            "还没有可私聊的人，先和朋友进同一个群",
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        else -> Column {
                            list.filter {
                                query.isBlank() || it.displayName.contains(query, true) ||
                                    it.username.contains(query, true)
                            }.forEach { user ->
                                Row(
                                    modifier = Modifier.fillMaxWidth()
                                        .clickable {
                                            scope.launch {
                                                try {
                                                    val roomId = state.api.openDm(user.id)
                                                    showDm = false
                                                    state.refreshRooms()
                                                    state.rooms.firstOrNull { it.id == roomId }
                                                        ?.let { onOpenRoom(it) }
                                                } catch (e: Exception) {
                                                    state.errorMessage = e.message
                                                }
                                            }
                                        }
                                        .padding(vertical = 8.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Avatar(
                                        api = state.api,
                                        userId = user.id,
                                        hasAvatar = user.hasAvatar,
                                        colorHex = user.color,
                                        size = 40.dp,
                                        refreshKey = user.avatarUpdatedAt,
                                    )
                                    Spacer(Modifier.width(10.dp))
                                    Column {
                                        Text(user.displayName)
                                        Text(
                                            "@${user.username}",
                                            style = MaterialTheme.typography.bodySmall,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = { showDm = false }) { Text("关闭") }
            },
        )
    }
}

@Composable
private fun Modifier.backgroundCircle(): Modifier =
    this.then(
        Modifier.background(
            color = MaterialTheme.colorScheme.primary,
            shape = CircleShape,
        ),
    )

@Composable
private fun RoomRow(room: GcRoom, onClick: () -> Unit) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable { onClick() }
            .padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (room.kind == "group") {
            GroupAvatar(size = 50.dp)
        } else {
            val other = room.members.firstOrNull()
            Box(
                modifier = Modifier
                    .size(50.dp)
                    .background(
                        parseHexColor(other?.color) ?: DaisyBlue,
                        CircleShape,
                    ),
                contentAlignment = Alignment.Center,
            ) {
                DrawnIcon(DaisyIcon.Person, androidx.compose.ui.graphics.Color.White, size = 28.dp)
            }
        }
        Spacer(Modifier.width(12.dp))
        Column(modifier = Modifier.weight(1f)) {
            Text(
                room.title,
                style = MaterialTheme.typography.bodyLarge,
                fontWeight = if (room.unread > 0) FontWeight.Bold else FontWeight.Normal,
                maxLines = 1,
            )
            val preview = when {
                room.mentioned -> "有人 @ 了你"
                !room.lastMsg.isNullOrBlank() ->
                    if (!room.lastSender.isNullOrBlank()) {
                        "${room.lastSender}：${room.lastMsg}"
                    } else {
                        room.lastMsg
                    }
                else -> ""
            }
            if (preview.isNotEmpty()) {
                Text(
                    preview,
                    style = MaterialTheme.typography.bodySmall,
                    color = if (room.mentioned) {
                        MaterialTheme.colorScheme.primary
                    } else {
                        MaterialTheme.colorScheme.onSurfaceVariant
                    },
                    maxLines = 1,
                )
            }
        }
        if (room.unread > 0) {
            Surface(shape = RoundedCornerShape(50), color = MaterialTheme.colorScheme.primary) {
                Text(
                    if (room.unread > 99) "99+" else "${room.unread}",
                    style = MaterialTheme.typography.labelSmall,
                    fontWeight = FontWeight.Bold,
                    color = MaterialTheme.colorScheme.onPrimary,
                    modifier = Modifier.padding(horizontal = 8.dp, vertical = 2.dp),
                )
            }
        }
    }
}
