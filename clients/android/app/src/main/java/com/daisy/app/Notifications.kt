package com.daisy.app

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat

/**
 * Local notifications for new chat messages arriving over SSE while the
 * app is in the background. (No FCM: the backend has no push channel, so
 * this only fires while the process and its SSE stream are alive.)
 * Follows the official guidance: a notification channel (API 26+),
 * POST_NOTIFICATIONS runtime permission on Android 13+, and a
 * PendingIntent with FLAG_IMMUTABLE that deep-links into the room.
 */
object Notifications {
    const val EXTRA_ROOM_ID = "com.daisy.app.ROOM_ID"
    private const val CHANNEL_ID = "messages"

    fun ensureChannel(context: Context) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                "新消息",
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply { description = "群聊和私聊的新消息" },
        )
    }

    fun permissionGranted(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED

    fun notifyMessage(context: Context, roomId: Int, title: String, text: String) {
        if (!permissionGranted(context)) return
        ensureChannel(context)
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(EXTRA_ROOM_ID, roomId)
        }
        val pending = PendingIntent.getActivity(
            context,
            roomId,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setAutoCancel(true)
            .setContentIntent(pending)
            .build()
        runCatching {
            NotificationManagerCompat.from(context).notify(roomId, notification)
        }
    }

    fun cancelRoom(context: Context, roomId: Int) {
        NotificationManagerCompat.from(context).cancel(roomId)
    }
}
