package com.daisy.app.ui

import android.os.Build
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.ui.platform.LocalContext
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

val DaisyBlue = Color(0xFF1A5FAF)
val DaisySky = Color(0xFF57B3EE)
val DaisyYellow = Color(0xFFF5C22F)

private val LightColors = lightColorScheme(
    primary = DaisyBlue,
    onPrimary = Color.White,
    primaryContainer = Color(0xFFD9EAFB),
    onPrimaryContainer = Color(0xFF0B2F57),
    secondary = Color(0xFF3E6E9E),
    tertiary = Color(0xFF8A6D00),
    background = Color(0xFFF7FAFD),
    surface = Color.White,
    surfaceVariant = Color(0xFFE7EEF5),
    onSurfaceVariant = Color(0xFF46586A),
)

private val DarkColors = darkColorScheme(
    primary = DaisySky,
    onPrimary = Color(0xFF06263F),
    primaryContainer = Color(0xFF144A7D),
    onPrimaryContainer = Color(0xFFD9EAFB),
    secondary = Color(0xFFA9C6DE),
    tertiary = DaisyYellow,
    background = Color(0xFF0D141C),
    surface = Color(0xFF141E29),
    surfaceVariant = Color(0xFF22303F),
    onSurfaceVariant = Color(0xFFB9C9D8),
)

/**
 * Material 3 theme. On Android 12+ (API 31) Material You dynamic color
 * (derived from the user's wallpaper) is used when [dynamicColor] is on;
 * below that, or when the user turns it off in Settings, the daisy brand
 * scheme is the fallback, per the official Compose theming guidance.
 */
@Composable
fun DaisyTheme(dynamicColor: Boolean = true, content: @Composable () -> Unit) {
    val dark = isSystemInDarkTheme()
    val context = LocalContext.current
    val colors = when {
        dynamicColor && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S ->
            if (dark) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context)
        dark -> DarkColors
        else -> LightColors
    }
    MaterialTheme(colorScheme = colors, content = content)
}
