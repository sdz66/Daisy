package com.daisy.app.ui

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
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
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
import com.daisy.app.GcCapabilities
import com.daisy.app.GcCapability
import kotlinx.coroutines.launch

/** Tool / skill switches backed by the real /gc-api/api/capabilities. */
@Composable
fun ToolsScreen(state: AppState) {
    val scope = rememberCoroutineScope()
    var caps by remember { mutableStateOf<GcCapabilities?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var toggling by remember { mutableStateOf<String?>(null) }

    suspend fun load() {
        try {
            caps = state.api.capabilities()
            error = null
        } catch (e: Exception) {
            error = e.message
        }
    }

    LaunchedEffect(Unit) { load() }

    fun toggle(kind: String, item: GcCapability, enabled: Boolean) {
        val current = caps ?: return
        // Optimistic flip, then reconcile with the server response.
        caps = if (kind == "tool") {
            current.copy(tools = current.tools.map {
                if (it.id == item.id) it.copy(enabled = enabled) else it
            })
        } else {
            current.copy(skills = current.skills.map {
                if (it.id == item.id) it.copy(enabled = enabled) else it
            })
        }
        toggling = "$kind:${item.id}"
        scope.launch {
            try {
                caps = state.api.setCapability(kind, item.id, enabled)
            } catch (e: Exception) {
                state.errorMessage = e.message
                load() // roll back to server truth
            } finally {
                toggling = null
            }
        }
    }

    Column(modifier = Modifier.fillMaxSize()) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(start = 20.dp, end = 8.dp, top = 14.dp, bottom = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                "工具技能",
                style = MaterialTheme.typography.headlineSmall,
                fontWeight = FontWeight.Bold,
                modifier = Modifier.weight(1f),
            )
            IconButton(onClick = { scope.launch { load() } }, modifier = Modifier.semantics { contentDescription = "刷新" }) {
                DrawnIcon(DaisyIcon.Refresh, MaterialTheme.colorScheme.primary, size = 23.dp)
            }
        }

        val current = caps
        when {
            current == null && error == null -> Box(
                modifier = Modifier.fillMaxSize(),
                contentAlignment = Alignment.Center,
            ) {
                CircularProgressIndicator(modifier = Modifier.size(30.dp))
            }
            current == null -> Column(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(28.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center,
            ) {
                Text(error ?: "加载失败", color = MaterialTheme.colorScheme.error)
            }
            else -> LazyColumn(
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp),
                verticalArrangement = Arrangement.spacedBy(2.dp),
            ) {
                item {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        DrawnIcon(DaisyIcon.Cpu, MaterialTheme.colorScheme.primary, size = 24.dp)
                        Spacer(Modifier.width(12.dp))
                        Column {
                            Text(
                                "模型",
                                style = MaterialTheme.typography.labelMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                            Text(
                                current.model.ifEmpty { "—" },
                                style = MaterialTheme.typography.bodyLarge,
                                fontWeight = FontWeight.SemiBold,
                            )
                        }
                    }
                }
                item { SectionTitle("工具") }
                items(current.tools, key = { "tool:${it.id}" }) { tool ->
                    CapabilityRow(
                        item = tool,
                        busy = toggling == "tool:${tool.id}",
                    ) { enabled -> toggle("tool", tool, enabled) }
                }
                item { SectionTitle("技能") }
                items(current.skills, key = { "skill:${it.id}" }) { skill ->
                    CapabilityRow(
                        item = skill,
                        busy = toggling == "skill:${skill.id}",
                    ) { enabled -> toggle("skill", skill, enabled) }
                }
                val note = current.note
                if (!note.isNullOrBlank()) {
                    item {
                        Spacer(Modifier.height(14.dp))
                        Text(
                            note,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun SectionTitle(text: String) {
    Text(
        text,
        style = MaterialTheme.typography.titleSmall,
        fontWeight = FontWeight.Bold,
        color = MaterialTheme.colorScheme.primary,
        modifier = Modifier.padding(top = 16.dp, bottom = 6.dp),
    )
}

@Composable
private fun CapabilityRow(
    item: GcCapability,
    busy: Boolean,
    onToggle: (Boolean) -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(item.name, style = MaterialTheme.typography.bodyLarge)
            if (!item.description.isNullOrBlank()) {
                Text(
                    item.description,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 2,
                )
            }
        }
        Spacer(Modifier.width(12.dp))
        if (busy) {
            CircularProgressIndicator(modifier = Modifier.size(22.dp), strokeWidth = 2.dp)
            Spacer(Modifier.width(12.dp))
        }
        Switch(checked = item.enabled, onCheckedChange = onToggle, enabled = !busy, modifier = Modifier.semantics { contentDescription = item.name })
    }
}
