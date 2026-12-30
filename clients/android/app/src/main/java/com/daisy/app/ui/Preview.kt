package com.daisy.app.ui

import android.annotation.SuppressLint
import android.webkit.WebView
import android.webkit.WebViewClient
import android.graphics.Bitmap
import android.graphics.pdf.PdfRenderer
import android.media.MediaPlayer
import android.os.ParcelFileDescriptor
import android.widget.MediaController
import android.widget.VideoView
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.TextButton
import androidx.compose.runtime.DisposableEffect
import androidx.compose.ui.platform.LocalContext
import java.io.File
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

private fun extOf(name: String) = name.lowercase().substringAfterLast('.', "")
private fun isPdfName(name: String) = extOf(name) == "pdf"
private fun isCsvName(name: String) = extOf(name) in listOf("csv", "tsv")
private fun isMarkdownName(name: String) = extOf(name) in listOf("md", "markdown")
private fun isAudioName(name: String) =
    extOf(name) in listOf("mp3", "m4a", "wav", "ogg", "aac", "webm")
private fun isVideoName(name: String) = extOf(name) in listOf("mp4", "mov", "webm")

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
                        isPdfName(name) -> PdfPreview(data)
                        isCsvName(name) -> CsvPreview(
                            String(data, Charsets.UTF_8),
                            tsv = extOf(name) == "tsv",
                        )
                        isMarkdownName(name) -> MarkdownPreview(String(data, Charsets.UTF_8))
                        isAudioName(name) -> AudioPreview(name, data)
                        isVideoName(name) -> VideoPreview(name, data)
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


@Composable
private fun PdfPreview(data: ByteArray) {
    val context = LocalContext.current
    var page by remember(data) { mutableStateOf(0) }
    var pageCount by remember(data) { mutableStateOf(0) }
    var bitmap by remember(data, page) { mutableStateOf<Bitmap?>(null) }
    var error by remember(data) { mutableStateOf<String?>(null) }
    LaunchedEffect(data, page) {
        try {
            val file = File(context.cacheDir, "preview-${data.size}.pdf")
            file.writeBytes(data)
            val fd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
            val renderer = PdfRenderer(fd)
            pageCount = renderer.pageCount
            val safePage = page.coerceIn(0, (renderer.pageCount - 1).coerceAtLeast(0))
            val pdfPage = renderer.openPage(safePage)
            val bmp = Bitmap.createBitmap(
                pdfPage.width * 2, pdfPage.height * 2, Bitmap.Config.ARGB_8888,
            )
            bmp.eraseColor(android.graphics.Color.WHITE)
            pdfPage.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            pdfPage.close()
            renderer.close()
            fd.close()
            bitmap = bmp
        } catch (e: Exception) {
            error = "PDF 打开失败：${e.message}"
        }
    }
    Column(modifier = Modifier.fillMaxSize()) {
        Box(
            modifier = Modifier.weight(1f).fillMaxWidth()
                .verticalScroll(rememberScrollState()),
            contentAlignment = Alignment.TopCenter,
        ) {
            val bmp = bitmap
            when {
                error != null -> Text(error!!, modifier = Modifier.padding(20.dp))
                bmp != null -> Image(
                    bitmap = bmp.asImageBitmap(),
                    contentDescription = "PDF 第 ${page + 1} 页",
                    modifier = Modifier.fillMaxWidth(),
                    contentScale = ContentScale.FillWidth,
                )
                else -> CircularProgressIndicator(modifier = Modifier.padding(24.dp))
            }
        }
        if (pageCount > 1) {
            Row(
                modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp),
                horizontalArrangement = androidx.compose.foundation.layout.Arrangement.Center,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                TextButton(enabled = page > 0, onClick = { page-- }) { Text("上一页") }
                Text("${page + 1} / $pageCount")
                TextButton(enabled = page < pageCount - 1, onClick = { page++ }) { Text("下一页") }
            }
        }
    }
}

@Composable
private fun CsvPreview(text: String, tsv: Boolean) {
    val rows = remember(text) {
        text.lines().filter { it.isNotBlank() }.take(200).map { line ->
            if (tsv) line.split("\t") else splitCsvLine(line)
        }
    }
    Column(
        modifier = Modifier.fillMaxSize()
            .verticalScroll(rememberScrollState())
            .horizontalScroll(rememberScrollState())
            .padding(12.dp),
    ) {
        rows.forEachIndexed { index, cells ->
            Row {
                cells.forEach { cell ->
                    Text(
                        cell,
                        style = MaterialTheme.typography.bodySmall,
                        fontWeight = if (index == 0) FontWeight.Bold else FontWeight.Normal,
                        modifier = Modifier.width(140.dp).padding(horizontal = 6.dp, vertical = 4.dp),
                        maxLines = 2,
                    )
                }
            }
        }
        if (rows.isEmpty()) Text("空表格")
    }
}

private fun splitCsvLine(line: String): List<String> {
    val cells = mutableListOf<String>()
    var current = StringBuilder()
    var quoted = false
    var i = 0
    while (i < line.length) {
        val c = line[i]
        when {
            c == '"' && quoted && i + 1 < line.length && line[i + 1] == '"' -> {
                current.append('"'); i++
            }
            c == '"' -> quoted = !quoted
            c == ',' && !quoted -> {
                cells += current.toString(); current = StringBuilder()
            }
            else -> current.append(c)
        }
        i++
    }
    cells += current.toString()
    return cells
}

@Composable
private fun MarkdownPreview(text: String) {
    Column(
        modifier = Modifier.fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(16.dp),
    ) {
        text.lines().forEach { raw ->
            val line = raw.trimEnd()
            when {
                line.startsWith("# ") -> Text(
                    stripMd(line.drop(2)),
                    style = MaterialTheme.typography.headlineSmall,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.padding(vertical = 6.dp),
                )
                line.startsWith("## ") -> Text(
                    stripMd(line.drop(3)),
                    style = MaterialTheme.typography.titleLarge,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.padding(vertical = 5.dp),
                )
                line.startsWith("### ") -> Text(
                    stripMd(line.drop(4)),
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.padding(vertical = 4.dp),
                )
                line.startsWith("- ") || line.startsWith("* ") -> Text(
                    "•  " + stripMd(line.drop(2)),
                    style = MaterialTheme.typography.bodyMedium,
                    modifier = Modifier.padding(start = 8.dp, bottom = 3.dp),
                )
                line.isBlank() -> Spacer(Modifier.height(8.dp))
                else -> Text(
                    stripMd(line),
                    style = MaterialTheme.typography.bodyMedium,
                    modifier = Modifier.padding(bottom = 3.dp),
                )
            }
        }
    }
}

private fun stripMd(text: String): String = text
    .replace(Regex("\\*\\*(.+?)\\*\\*"), "$1")
    .replace(Regex("`([^`]+)`"), "$1")
    .replace(Regex("\\[(.+?)\\]\\([^)]+\\)"), "$1")

@Composable
private fun AudioPreview(name: String, data: ByteArray) {
    val context = LocalContext.current
    var playing by remember(name) { mutableStateOf(false) }
    var error by remember(name) { mutableStateOf<String?>(null) }
    val playerRef = remember { arrayOfNulls<MediaPlayer>(1) }
    DisposableEffect(name) {
        onDispose { playerRef[0]?.release(); playerRef[0] = null }
    }
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        DrawnIcon(DaisyIcon.Mic, MaterialTheme.colorScheme.primary, size = 44.dp)
        Spacer(Modifier.height(12.dp))
        Text(name, style = MaterialTheme.typography.bodyMedium)
        Spacer(Modifier.height(16.dp))
        TextButton(onClick = {
            try {
                val player = playerRef[0]
                if (playing && player != null) {
                    player.pause(); playing = false
                } else if (player != null) {
                    player.start(); playing = true
                } else {
                    val file = File(context.cacheDir, "preview-$name")
                    file.writeBytes(data)
                    val mp = MediaPlayer()
                    mp.setDataSource(file.absolutePath)
                    mp.setOnCompletionListener { playing = false }
                    mp.prepare(); mp.start()
                    playerRef[0] = mp; playing = true
                }
            } catch (e: Exception) {
                error = "播放失败：${e.message}"
            }
        }) { Text(if (playing) "暂停" else "播放") }
        error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
    }
}

@Composable
private fun VideoPreview(name: String, data: ByteArray) {
    val context = LocalContext.current
    val file = remember(name, data.size) {
        File(context.cacheDir, "preview-$name").apply { writeBytes(data) }
    }
    AndroidView(
        modifier = Modifier.fillMaxSize(),
        factory = { ctx ->
            VideoView(ctx).apply {
                setVideoPath(file.absolutePath)
                val controller = MediaController(ctx)
                controller.setAnchorView(this)
                setMediaController(controller)
                setOnPreparedListener { it.start() }
            }
        },
    )
}
