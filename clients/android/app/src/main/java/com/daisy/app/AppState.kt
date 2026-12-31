package com.daisy.app

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.launch
import org.json.JSONObject

/** Single source of truth for the signed-in session, rooms and SSE events. */
class AppState(val api: ApiClient, private val appContext: Context) : ViewModel() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var eventJob: Job? = null
    private var bootstrapped = false

    /** Set by MainActivity onStart/onStop; gates background notifications. */
    @Volatile var foreground: Boolean = true

    var dynamicColor by mutableStateOf(api.dynamicColor)
        private set

    fun updateDynamicColor(enabled: Boolean) {
        dynamicColor = enabled
        api.dynamicColor = enabled
    }

    /** Room to open from a notification tap; consumed by the tab screen. */
    var pendingRoomId by mutableStateOf<Int?>(null)

    var me by mutableStateOf<GcUser?>(null)
        private set
    var rooms by mutableStateOf<List<GcRoom>>(emptyList())
        private set
    var loading by mutableStateOf(true)
        private set
    var errorMessage by mutableStateOf<String?>(null)

    /** Raw SSE frames; room screens pick out their own messages. */
    private val _events = MutableSharedFlow<JSONObject>(extraBufferCapacity = 64)
    val events: SharedFlow<JSONObject> = _events

    val privateRoom: GcRoom? get() = rooms.firstOrNull { it.isPrivateAgent }
    val groupRooms: List<GcRoom> get() = rooms.filter { !it.isPrivateAgent }
    val groupUnread: Int get() = groupRooms.sumOf { it.unread }

    suspend fun bootstrap() {
        if (bootstrapped) return // ViewModel survives rotation; don't refetch
        bootstrapped = true
        loading = true
        try {
            if (api.token != null) {
                me = api.me()
                if (me != null) {
                    refreshRooms()
                    startEvents()
                }
            }
        } catch (e: Exception) {
            errorMessage = e.message
        } finally {
            loading = false
        }
    }

    suspend fun refreshRooms() {
        try {
            rooms = api.rooms()
        } catch (e: Exception) {
            errorMessage = e.message
        }
    }

    fun refreshRoomsAsync() {
        scope.launch { refreshRooms() }
    }

    private fun startEvents() {
        eventJob?.cancel()
        eventJob = scope.launch {
            api.streamEvents { event ->
                _events.tryEmit(event)
                maybeNotify(event)
                // Any frame can change unread counts / last message.
                refreshRoomsAsync()
            }
        }
    }

    suspend fun signedIn(user: GcUser) {
        me = user
        refreshRooms()
        startEvents()
    }

    fun updateMe(user: GcUser) {
        me = user
    }

    /** Local notification for a new message while backgrounded. */
    private fun maybeNotify(event: JSONObject) {
        if (foreground) return
        if (event.optString("type") != "message") return
        val message = event.optJSONObject("message")
            ?.let { runCatching { GcMessage.fromJson(it) }.getOrNull() } ?: return
        if (message.senderId == me?.id || message.recalled) return
        val roomTitle = rooms.firstOrNull { it.id == message.roomId }?.title
        val title = when {
            roomTitle.isNullOrBlank() -> message.senderName
            roomTitle == message.senderName -> roomTitle
            else -> "$roomTitle · ${message.senderName}"
        }
        val text = message.displayText.ifEmpty {
            message.file?.let { "[文件] ${it.name}" } ?: "新消息"
        }
        Notifications.notifyMessage(appContext, message.roomId, title, text)
    }

    suspend fun signOut() {
        eventJob?.cancel()
        eventJob = null
        api.logout()
        me = null
        rooms = emptyList()
    }
}

class AppStateFactory(private val context: Context) : ViewModelProvider.Factory {
    @Suppress("UNCHECKED_CAST")
    override fun <T : ViewModel> create(modelClass: Class<T>): T {
        val appContext = context.applicationContext
        return AppState(ApiClient(appContext), appContext) as T
    }
}
