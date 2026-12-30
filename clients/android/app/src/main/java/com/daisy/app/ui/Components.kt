package com.daisy.app.ui

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.daisy.app.ApiClient

fun decodeBitmap(bytes: ByteArray): Bitmap? =
    runCatching { BitmapFactory.decodeByteArray(bytes, 0, bytes.size) }.getOrNull()

fun parseHexColor(hex: String?): Color? {
    if (hex.isNullOrBlank()) return null
    return runCatching {
        val cleaned = hex.removePrefix("#")
        val value = cleaned.toLong(16)
        when (cleaned.length) {
            6 -> Color(0xFF000000 or value)
            8 -> Color(value)
            else -> null
        }
    }.getOrNull()
}

/** Round avatar: uploaded image when available, drawn person glyph otherwise. */
@Composable
fun Avatar(
    api: ApiClient,
    userId: Int,
    hasAvatar: Boolean,
    colorHex: String?,
    size: Dp = 44.dp,
    refreshKey: Long = 0L,
) {
    var bitmap by remember(userId, hasAvatar, refreshKey) { mutableStateOf<Bitmap?>(null) }
    LaunchedEffect(userId, hasAvatar, refreshKey) {
        bitmap = if (hasAvatar) api.avatarBytes(userId)?.let { decodeBitmap(it) } else null
    }
    val bg = parseHexColor(colorHex) ?: DaisyBlue
    Box(
        modifier = Modifier
            .size(size)
            .clip(CircleShape)
            .background(bg),
        contentAlignment = Alignment.Center,
    ) {
        val bmp = bitmap
        if (bmp != null) {
            Image(
                bitmap = bmp.asImageBitmap(),
                contentDescription = null,
                modifier = Modifier.size(size),
                contentScale = ContentScale.Crop,
            )
        } else {
            DrawnIcon(DaisyIcon.Person, Color.White, size = size * 0.58f)
        }
    }
}

@Composable
fun GroupAvatar(size: Dp = 48.dp) {
    Box(
        modifier = Modifier
            .size(size)
            .clip(CircleShape)
            .background(MaterialTheme.colorScheme.primaryContainer),
        contentAlignment = Alignment.Center,
    ) {
        DrawnIcon(
            DaisyIcon.People,
            MaterialTheme.colorScheme.onPrimaryContainer,
            size = size * 0.56f,
        )
    }
}

fun formatBytes(size: Long): String = when {
    size < 1024 -> "$size B"
    size < 1024 * 1024 -> "${size / 1024} KB"
    else -> String.format("%.1f MB", size / 1024.0 / 1024.0)
}
