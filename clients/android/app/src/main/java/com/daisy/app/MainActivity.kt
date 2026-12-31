package com.daisy.app

import android.Manifest
import android.content.Intent
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.selection.selectable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.daisy.app.ui.DaisyIcon
import com.daisy.app.ui.DaisyMark
import com.daisy.app.ui.DaisyTheme
import com.daisy.app.ui.DrawnIcon
import com.daisy.app.ui.GroupsScreen
import com.daisy.app.ui.LoginScreen
import com.daisy.app.ui.RoomScreen
import com.daisy.app.ui.SettingsScreen
import com.daisy.app.ui.ToolsScreen

class MainActivity : ComponentActivity() {
    private var stateRef: AppState? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // Edge-to-edge (enforced on Android 15+); insets handled via
        // statusBarsPadding / navigationBarsPadding in the Compose tree.
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        Notifications.ensureChannel(this)
        setContent {
            // ViewModel: session + SSE survive rotation / config changes.
            val state: AppState = viewModel(factory = AppStateFactory(this))
            stateRef = state
            DisposableEffect(state) {
                handleIntent(intent, state)
                onDispose { }
            }
            DaisyTheme(dynamicColor = state.dynamicColor) {
                Surface(
                    modifier = Modifier.fillMaxSize(),
                    color = MaterialTheme.colorScheme.background,
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxSize()
                            .statusBarsPadding(),
                    ) {
                        RootScreen(state)
                    }
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        stateRef?.let { handleIntent(intent, it) }
    }

    override fun onStart() {
        super.onStart()
        stateRef?.foreground = true
    }

    override fun onStop() {
        stateRef?.foreground = false
        super.onStop()
    }

    private fun handleIntent(intent: Intent?, state: AppState) {
        val roomId = intent?.getIntExtra(Notifications.EXTRA_ROOM_ID, -1) ?: -1
        if (roomId > 0) {
            state.pendingRoomId = roomId
            Notifications.cancelRoom(this, roomId)
        }
    }
}

@Composable
private fun RootScreen(state: AppState) {
    LaunchedEffect(Unit) { state.bootstrap() }

    when {
        state.loading -> Column(
            modifier = Modifier.fillMaxSize(),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center,
        ) {
            DaisyMark(size = 76.dp)
            Spacer(Modifier.height(18.dp))
            CircularProgressIndicator(modifier = Modifier.size(28.dp))
        }
        state.me == null -> LoginScreen(state)
        else -> MainTabScreen(state)
    }

    state.errorMessage?.let { message ->
        AlertDialog(
            onDismissRequest = { state.errorMessage = null },
            title = { Text("出错了") },
            text = { Text(message) },
            confirmButton = {
                TextButton(onClick = { state.errorMessage = null }) { Text("知道了") }
            },
        )
    }
}

/**
 * Four-entry navigation, icon only (labels are accessibility-only),
 * floating pill bar like the iOS client.
 */
@Composable
private fun MainTabScreen(state: AppState) {
    var tab by rememberSaveable { mutableIntStateOf(0) }
    var openRoomId by rememberSaveable { mutableStateOf<Int?>(null) }
    val openRoom = state.rooms.firstOrNull { it.id == openRoomId }

    // Notification deep link.
    LaunchedEffect(state.pendingRoomId, state.rooms) {
        val target = state.pendingRoomId ?: return@LaunchedEffect
        if (state.rooms.any { it.id == target }) {
            tab = 1
            openRoomId = target
            state.pendingRoomId = null
        }
    }

    // Contextual POST_NOTIFICATIONS request (Android 13+): after login,
    // with rationale, never on first launch before sign-in.
    val context = LocalContext.current
    var showNotifRationale by rememberSaveable { mutableStateOf(false) }
    val notifLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission(),
    ) { }
    LaunchedEffect(Unit) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            !Notifications.permissionGranted(context)
        ) {
            showNotifRationale = true
        }
    }
    if (showNotifRationale) {
        AlertDialog(
            onDismissRequest = { showNotifRationale = false },
            title = { Text("开启新消息通知？") },
            text = { Text("app 在后台时，新消息会通过系统通知提醒你。") },
            confirmButton = {
                TextButton(
                    onClick = {
                        showNotifRationale = false
                        notifLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
                    },
                ) { Text("开启") }
            },
            dismissButton = {
                TextButton(onClick = { showNotifRationale = false }) { Text("暂不") }
            },
        )
    }

    BackHandler(enabled = openRoom != null) { openRoomId = null }

    Box(modifier = Modifier.fillMaxSize()) {
        // Large-screen / foldable: cap content width and center it.
        Box(
            modifier = Modifier
                .fillMaxSize()
                .padding(bottom = 76.dp),
            contentAlignment = Alignment.TopCenter,
        ) {
            Column(
                modifier = Modifier
                    .widthIn(max = 900.dp)
                    .fillMaxSize(),
            ) {
            when {
                openRoom != null -> RoomScreen(
                    state = state,
                    room = openRoom,
                    onBack = { openRoomId = null },
                )
                tab == 0 -> {
                    val room = state.privateRoom
                    if (room != null) {
                        RoomScreen(state = state, room = room, isHome = true)
                    } else {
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
                                "你好，${state.me?.displayName ?: ""}",
                                style = MaterialTheme.typography.titleLarge,
                                fontWeight = FontWeight.Bold,
                            )
                            Spacer(Modifier.height(6.dp))
                            Text(
                                "今天想聊些什么？",
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                            Spacer(Modifier.height(18.dp))
                            Button(onClick = { state.refreshRoomsAsync() }) {
                                DrawnIcon(
                                    DaisyIcon.Refresh,
                                    MaterialTheme.colorScheme.onPrimary,
                                    size = 18.dp,
                                )
                                Spacer(Modifier.size(6.dp))
                                Text("刷新")
                            }
                        }
                    }
                }
                tab == 1 -> GroupsScreen(state) { room -> openRoomId = room.id }
                tab == 2 -> ToolsScreen(state)
                else -> SettingsScreen(state)
            }
            }
        }

        // Floating icon-only pill navigation.
        Surface(
            shape = RoundedCornerShape(50),
            color = MaterialTheme.colorScheme.surface.copy(alpha = 0.94f),
            tonalElevation = 3.dp,
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .navigationBarsPadding()
                .padding(horizontal = 18.dp, vertical = 10.dp)
                .shadow(10.dp, RoundedCornerShape(50)),
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 10.dp, vertical = 7.dp),
                horizontalArrangement = Arrangement.SpaceEvenly,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                TabButton(
                    selected = tab == 0 && openRoom == null,
                    label = "私聊",
                    badge = 0,
                    onClick = { tab = 0; openRoomId = null },
                ) { selected ->
                    DaisyMark(
                        size = 29.dp,
                        modifier = Modifier.alpha(if (selected) 1f else 0.45f),
                    )
                }
                TabButton(
                    selected = tab == 1 || openRoom != null,
                    label = "群聊",
                    badge = state.groupUnread,
                    onClick = { tab = 1; openRoomId = null },
                ) { selected ->
                    DrawnIcon(
                        DaisyIcon.Chat,
                        if (selected) MaterialTheme.colorScheme.primary
                        else MaterialTheme.colorScheme.onSurfaceVariant,
                        size = 26.dp,
                    )
                }
                TabButton(
                    selected = tab == 2 && openRoom == null,
                    label = "工具技能",
                    badge = 0,
                    onClick = { tab = 2; openRoomId = null },
                ) { selected ->
                    DrawnIcon(
                        DaisyIcon.Wrench,
                        if (selected) MaterialTheme.colorScheme.primary
                        else MaterialTheme.colorScheme.onSurfaceVariant,
                        size = 26.dp,
                    )
                }
                TabButton(
                    selected = tab == 3 && openRoom == null,
                    label = "设置",
                    badge = 0,
                    onClick = { tab = 3; openRoomId = null },
                ) { selected ->
                    DrawnIcon(
                        DaisyIcon.Gear,
                        if (selected) MaterialTheme.colorScheme.primary
                        else MaterialTheme.colorScheme.onSurfaceVariant,
                        size = 26.dp,
                    )
                }
            }
        }
    }
}

@Composable
private fun TabButton(
    selected: Boolean,
    label: String,
    badge: Int,
    onClick: () -> Unit,
    icon: @Composable (Boolean) -> Unit,
) {
    Box(
        modifier = Modifier
            // 48dp minimum touch target (Material accessibility guidance).
            .size(width = 62.dp, height = 48.dp)
            .clip(RoundedCornerShape(50))
            .background(
                if (selected) MaterialTheme.colorScheme.primaryContainer
                else Color.Transparent,
            )
            .selectable(selected = selected, role = Role.Tab) { onClick() }
            .semantics {
                contentDescription =
                    if (badge > 0) "$label，$badge 条未读" else label
                this.selected = selected
            },
        contentAlignment = Alignment.Center,
    ) {
        icon(selected)
        if (badge > 0) {
            Box(
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .padding(top = 2.dp, end = 6.dp)
                    .clip(CircleShape)
                    .background(MaterialTheme.colorScheme.primary)
                    .padding(horizontal = 5.dp, vertical = 1.dp),
            ) {
                Text(
                    if (badge > 99) "99+" else "$badge",
                    style = MaterialTheme.typography.labelSmall,
                    fontWeight = FontWeight.Bold,
                    color = MaterialTheme.colorScheme.onPrimary,
                )
            }
        }
    }
}
