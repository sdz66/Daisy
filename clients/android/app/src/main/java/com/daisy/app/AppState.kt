package com.daisy.app

import androidx.compose.runtime.getValue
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
class AppState(val api: ApiClient) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var eventJob: Job? = null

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

    suspend fun signOut() {
        eventJob?.cancel()
        eventJob = null
        api.logout()
        me = null
        rooms = emptyList()
    }
}
