package com.daisy.app.ui

import android.annotation.SuppressLint
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties

private fun isHtmlName(name: String): Boolean =
    name.lowercase().endsWith(".html") || name.lowercase().endsWith(".htm")

private fun isImageName(name: String): Boolean =
    listOf(".png", ".jpg", ".jpeg", ".gif", ".webp", ".bmp").any { name.lowercase().endsWith(it) }

private fun isTextName(name: String): Boolean =
    listOf(
        ".txt", ".md", ".json", ".csv", ".log", ".py", ".js", ".ts", ".tsx",
        ".kt", ".swift", ".css", ".xml", ".yml", ".yaml", ".toml", ".sh",
    ).any { name.lowercase().endsWith(it) }

/** Embedded HTML rendering for chat cards and the fullscreen preview. */
@SuppressLint("SetJavaScriptEnabled")
@Composable
fun HtmlWebView(html: String, modifier: Modifier = Modifier) {
    AndroidView(
        modifier = modifier,
        factory = { context ->
            WebView(context).apply {
                settings.javaScriptEnabled = true
                settings.domStorageEnabled = true
                settings.loadWithOverviewMode = true
                settings.useWideViewPort = true
                webViewClient = WebViewClient()
            }
        },
        update = { webView ->
            if (webView.tag != html) {
                webView.tag = html
                webView.loadDataWithBaseURL(null, html, "text/html", "UTF-8", null)
            }
        },
    )
}

/**
 * In-chat HTML card: fetches the authenticated preview and renders it
 * inline in a WebView; the expand button opens the fullscreen preview.
 */
@Composable
fun InlineHtmlCard(
    name: String,
    loadBytes: suspend () -> ByteArray,
    onExpand: () -> Unit,
) {
    var html by remember(name) { mutableStateOf<String?>(null) }
    var error by remember(name) { mutableStateOf<String?>(null) }
    LaunchedEffect(name) {
        try {
            html = String(loadBytes(), Charsets.UTF_8)
        } catch (e: Exception) {
            error = e.message ?: "预览加载失败"
        }
    }
    Surface(
        shape = RoundedCornerShape(16.dp),
        color = MaterialTheme.colorScheme.surface,
        tonalElevation = 1.dp,
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(16.dp)),
    ) {
        Column {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(start = 12.dp, end = 4.dp, top = 4.dp, bottom = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                DrawnIcon(DaisyIcon.Eye, MaterialTheme.colorScheme.primary, size = 18.dp)
                Text(
                    name,
                    style = MaterialTheme.typography.labelLarge,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier
                        .weight(1f)
                        .padding(start = 8.dp),
                    maxLines = 1,
                )
                IconButton(onClick = onExpand, modifier = Modifier.size(36.dp)) {
                    DrawnIcon(
                        DaisyIcon.Expand,
                        MaterialTheme.colorScheme.onSurfaceVariant,
                        size = 18.dp,
                    )
                }
            }
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(300.dp)
                    .background(MaterialTheme.colorScheme.surfaceVariant),
                contentAlignment = Alignment.Center,
            ) {
                when {
                    html != null -> HtmlWebView(html!!, Modifier.fillMaxSize())
                    error != null -> Text(
                        error!!,
                        color = MaterialTheme.colorScheme.error,
                        style = MaterialTheme.typography.bodySmall,
                        modifier = Modifier.padding(16.dp),
                    )
                    else -> CircularProgressIndicator(modifier = Modifier.size(28.dp))
                }
            }
        }
    }
}

/** Fullscreen preview for HTML / images / documents. */
@Composable
fun PreviewDialog(
    name: String,
    loadBytes: suspend () -> ByteArray,
    onDismiss: () -> Unit,
) {
    var bytes by remember(name) { mutableStateOf<ByteArray?>(null) }
    var error by remember(name) { mutableStateOf<String?>(null) }
    LaunchedEffect(name) {
        try {
            bytes = loadBytes()
        } catch (e: Exception) {
            error = e.message ?: "预览加载失败"
        }
    }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false),
    ) {
        Surface(
            modifier = Modifier
                .fillMaxSize()
                .padding(12.dp),
            shape = RoundedCornerShape(20.dp),
            color = MaterialTheme.colorScheme.surface,
        ) {
            Column {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(start = 16.dp, end = 4.dp, top = 6.dp, bottom = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        name,
                        style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1,
                        modifier = Modifier.weight(1f),
                    )
                    IconButton(onClick = onDismiss) {
                        DrawnIcon(DaisyIcon.Close, MaterialTheme.colorScheme.onSurface, size = 22.dp)
                    }
                }
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .weight(1f),
                    contentAlignment = Alignment.Center,
                ) {
                    val data = bytes
                    when {
                        error != null -> Text(
                            error!!,
                            color = MaterialTheme.colorScheme.error,
                            modifier = Modifier.padding(20.dp),
                        )
                        data == null -> CircularProgressIndicator()
                        isHtmlName(name) -> HtmlWebView(
                            String(data, Charsets.UTF_8),
                            Modifier.fillMaxSize(),
                        )
                        isImageName(name) -> {
                            val bmp = remember(data) { decodeBitmap(data) }
                            if (bmp != null) {
                                Image(
                                    bitmap = bmp.asImageBitmap(),
                                    contentDescription = name,
                                    modifier = Modifier.fillMaxSize(),
                                    contentScale = ContentScale.Fit,
                                )
                            } else {
                                Text("图片解不开", modifier = Modifier.padding(20.dp))
                            }
                        }
                        isTextName(name) || data.size < 512 * 1024 -> {
                            val text = remember(data) {
                                runCatching { String(data, Charsets.UTF_8) }
                                    .getOrDefault("（二进制文件，${formatBytes(data.size.toLong())}）")
                            }
                            SelectionContainer {
                                Text(
                                    text,
                                    fontFamily = FontFamily.Monospace,
                                    style = MaterialTheme.typography.bodySmall,
                                    modifier = Modifier
                                        .fillMaxSize()
                                        .verticalScroll(rememberScrollState())
                                        .padding(16.dp),
                                )
                            }
                        }
                        else -> Text(
                            "这个文件没法直接预览（${formatBytes(data.size.toLong())}）",
                            modifier = Modifier.padding(20.dp),
                        )
                    }
                }
            }
        }
    }
}
