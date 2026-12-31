package com.daisy.app.ui

import android.net.Uri
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.daisy.app.AppState
import kotlinx.coroutines.launch

@Composable
fun SettingsScreen(state: AppState) {
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val me = state.me
    var displayName by remember(me?.id) { mutableStateOf(me?.displayName ?: "") }
    var serverUrl by remember { mutableStateOf(state.api.serverUrl) }
    var saved by remember { mutableStateOf(false) }
    var serverSaved by remember { mutableStateOf(false) }
    var confirmLogout by remember { mutableStateOf(false) }
    var avatarRefresh by remember { mutableStateOf(0L) }

    LaunchedEffect(me?.displayName) {
        if (displayName.isEmpty()) displayName = me?.displayName ?: ""
    }

    // System photo picker (Android 13+): no storage permission needed.
    val avatarLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.PickVisualMedia(),
    ) { uri: Uri? ->
        if (uri == null) return@rememberLauncherForActivityResult
        scope.launch {
            try {
                val resolver = context.contentResolver
                val mime = resolver.getType(uri) ?: "image/png"
                val bytes = resolver.openInputStream(uri)?.use { it.readBytes() }
                    ?: throw IllegalStateException("读不到这张图")
                val user = state.api.uploadAvatar(bytes, mime)
                state.updateMe(user)
                avatarRefresh = System.currentTimeMillis()
            } catch (e: Exception) {
                state.errorMessage = e.message
            }
        }
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 20.dp, vertical = 14.dp),
    ) {
        Text(
            "设置",
            style = MaterialTheme.typography.headlineSmall,
            fontWeight = FontWeight.Bold,
        )
        Spacer(Modifier.height(20.dp))

        // Profile
        Row(verticalAlignment = Alignment.CenterVertically) {
            if (me != null) {
                Avatar(
                    api = state.api,
                    userId = me.id,
                    hasAvatar = me.hasAvatar,
                    colorHex = me.color,
                    size = 60.dp,
                    refreshKey = avatarRefresh + me.avatarUpdatedAt,
                )
            }
            Spacer(Modifier.width(14.dp))
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    me?.displayName ?: "",
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.SemiBold,
                )
                Text(
                    "@${me?.username ?: ""}",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            OutlinedButton(
                onClick = {
                    avatarLauncher.launch(
                        PickVisualMediaRequest(
                            ActivityResultContracts.PickVisualMedia.ImageOnly,
                        ),
                    )
                },
                shape = RoundedCornerShape(50),
            ) {
                DrawnIcon(DaisyIcon.Camera, MaterialTheme.colorScheme.primary, size = 18.dp)
                Spacer(Modifier.width(6.dp))
                Text("换头像")
            }
        }

        Spacer(Modifier.height(22.dp))
        OutlinedTextField(
            value = displayName,
            onValueChange = { displayName = it; saved = false },
            label = { Text("姓名") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(10.dp))
        Button(
            onClick = {
                scope.launch {
                    try {
                        state.updateMe(state.api.updateProfile(displayName.trim()))
                        saved = true
                    } catch (e: Exception) {
                        state.errorMessage = e.message
                    }
                }
            },
            enabled = displayName.isNotBlank() && displayName.trim() != me?.displayName,
            shape = RoundedCornerShape(50),
        ) {
            if (saved) {
                DrawnIcon(DaisyIcon.Check, MaterialTheme.colorScheme.onPrimary, size = 18.dp)
                Spacer(Modifier.width(6.dp))
            }
            Text(if (saved) "已保存" else "保存姓名")
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            Spacer(Modifier.height(30.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        "Material You 动态取色",
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.Bold,
                    )
                    Text(
                        "跟随壁纸生成配色；关掉用 daisy 品牌色。",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                Switch(
                    checked = state.dynamicColor,
                    onCheckedChange = { state.updateDynamicColor(it) },
                )
            }
        }

        Spacer(Modifier.height(30.dp))
        Text(
            "服务器",
            style = MaterialTheme.typography.titleSmall,
            fontWeight = FontWeight.Bold,
            color = MaterialTheme.colorScheme.primary,
        )
        Spacer(Modifier.height(10.dp))
        OutlinedTextField(
            value = serverUrl,
            onValueChange = { serverUrl = it; serverSaved = false },
            label = { Text("后端地址") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(6.dp))
        Text(
            "改地址后退出重新登录生效。",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Spacer(Modifier.height(10.dp))
        OutlinedButton(
            onClick = {
                state.api.serverUrl = serverUrl
                serverUrl = state.api.serverUrl
                serverSaved = true
            },
            enabled = serverUrl.trim().trimEnd('/') != state.api.serverUrl,
            shape = RoundedCornerShape(50),
        ) {
            Text(if (serverSaved) "已保存地址" else "保存地址")
        }

        Spacer(Modifier.height(38.dp))
        Button(
            onClick = { confirmLogout = true },
            colors = ButtonDefaults.buttonColors(
                containerColor = MaterialTheme.colorScheme.errorContainer,
                contentColor = MaterialTheme.colorScheme.onErrorContainer,
            ),
            shape = RoundedCornerShape(50),
            modifier = Modifier.fillMaxWidth(),
        ) {
            DrawnIcon(DaisyIcon.Logout, MaterialTheme.colorScheme.onErrorContainer, size = 19.dp)
            Spacer(Modifier.width(8.dp))
            Text("退出登录")
        }
        Spacer(Modifier.height(24.dp))
        Text(
            "daisy 安卓客户端 · 对接 ${state.api.serverUrl}",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.align(Alignment.CenterHorizontally),
        )
    }

    if (confirmLogout) {
        AlertDialog(
            onDismissRequest = { confirmLogout = false },
            title = { Text("退出登录？") },
            text = { Text("退出后需要重新输入网站密码和账号密码。") },
            confirmButton = {
                TextButton(
                    onClick = {
                        confirmLogout = false
                        scope.launch { state.signOut() }
                    },
                ) {
                    Text("退出", color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = {
                TextButton(onClick = { confirmLogout = false }) { Text("取消") }
            },
        )
    }
}
