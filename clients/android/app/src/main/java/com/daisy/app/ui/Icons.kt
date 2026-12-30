package com.daisy.app.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlin.math.cos
import kotlin.math.sin

/**
 * Drawn vector icons (SF-Symbols style strokes), no text-as-icon and no
 * icon-font dependency. Everything is drawn on a 24x24 grid and scaled.
 */
enum class DaisyIcon {
    Chat, People, Wrench, Gear, Plus, Search, Send, Paperclip, Eye, Ticket,
    Person, Check, Back, Copy, At, Image, Doc, Logout, Refresh, Close,
    Expand, ChevronRight, Cpu, Camera, Mic, Play, Pause,
}

@Composable
fun DrawnIcon(
    icon: DaisyIcon,
    tint: Color,
    modifier: Modifier = Modifier,
    size: Dp = 24.dp,
) {
    Canvas(modifier.size(size)) {
        val u = this.size.minDimension / 24f
        fun p(x: Float, y: Float) = Offset(x * u, y * u)
        val stroke = Stroke(width = 1.8f * u, cap = StrokeCap.Round, join = StrokeJoin.Round)
        val thin = Stroke(width = 1.5f * u, cap = StrokeCap.Round, join = StrokeJoin.Round)

        fun line(x1: Float, y1: Float, x2: Float, y2: Float, s: Stroke = stroke) =
            drawLine(tint, p(x1, y1), p(x2, y2), strokeWidth = s.width, cap = StrokeCap.Round)

        fun circle(cx: Float, cy: Float, r: Float, filled: Boolean = false) {
            if (filled) drawCircle(tint, r * u, p(cx, cy))
            else drawCircle(tint, r * u, p(cx, cy), style = stroke)
        }

        fun roundRect(x: Float, y: Float, w: Float, h: Float, r: Float) =
            drawRoundRect(
                tint, topLeft = p(x, y), size = Size(w * u, h * u),
                cornerRadius = CornerRadius(r * u, r * u), style = stroke,
            )

        fun bubble(x: Float, y: Float, w: Float, h: Float, tailX: Float) {
            roundRect(x, y, w, h, 3.5f)
            val path = Path().apply {
                moveTo((tailX - 2f) * u, (y + h - 0.4f) * u)
                lineTo(tailX * u, (y + h + 2.6f) * u)
                lineTo((tailX + 2.6f) * u, (y + h - 0.4f) * u)
            }
            drawPath(path, tint, style = stroke)
            // cover the rect edge where the tail attaches
            drawLine(
                tint, p(tailX - 1.8f, y + h), p(tailX + 2.4f, y + h),
                strokeWidth = stroke.width, cap = StrokeCap.Round,
            )
        }

        when (icon) {
            DaisyIcon.Chat -> {
                bubble(3f, 4f, 13f, 10f, 7f)
                // second bubble peeking behind, bottom right
                drawArc(
                    tint, startAngle = -40f, sweepAngle = 190f, useCenter = false,
                    topLeft = p(12.5f, 10.5f), size = Size(8.5f * u, 8.5f * u), style = stroke,
                )
                line(19.5f, 18.6f, 19.5f, 21f)
                line(16.8f, 19.4f, 19.5f, 21f)
            }
            DaisyIcon.People -> {
                circle(9f, 8.5f, 3.4f)
                drawArc(
                    tint, startAngle = 180f, sweepAngle = 180f, useCenter = false,
                    topLeft = p(3.2f, 13.5f), size = Size(11.6f * u, 8f * u), style = stroke,
                )
                drawArc(
                    tint, startAngle = -95f, sweepAngle = 150f, useCenter = false,
                    topLeft = p(13.6f, 5.6f), size = Size(6.4f * u, 6.4f * u), style = stroke,
                )
                drawArc(
                    tint, startAngle = 205f, sweepAngle = 130f, useCenter = false,
                    topLeft = p(13.8f, 14.2f), size = Size(7.6f * u, 6.4f * u), style = stroke,
                )
            }
            DaisyIcon.Wrench -> {
                val path = Path().apply {
                    moveTo(14.8f * u, 4.2f * u)
                    // open jaw
                    arcTo(
                        androidx.compose.ui.geometry.Rect(
                            9.4f * u, 2.8f * u, 19.6f * u, 13f * u,
                        ),
                        startAngleDegrees = -55f, sweepAngleDegrees = 235f, forceMoveTo = false,
                    )
                    lineTo(5.2f * u, 17.6f * u)
                    arcTo(
                        androidx.compose.ui.geometry.Rect(
                            2.8f * u, 15.2f * u, 8.8f * u, 21.2f * u,
                        ),
                        startAngleDegrees = 135f, sweepAngleDegrees = 180f, forceMoveTo = false,
                    )
                    lineTo(12.6f * u, 10.4f * u)
                    lineTo(15.4f * u, 12.6f * u)
                    lineTo(18.6f * u, 7.6f * u)
                    close()
                }
                drawPath(path, tint, style = stroke)
            }
            DaisyIcon.Gear -> {
                for (i in 0 until 6) {
                    val a = Math.toRadians(i * 60.0)
                    val x1 = 12f + 6.4f * cos(a).toFloat()
                    val y1 = 12f + 6.4f * sin(a).toFloat()
                    val x2 = 12f + 9.2f * cos(a).toFloat()
                    val y2 = 12f + 9.2f * sin(a).toFloat()
                    drawLine(
                        tint, p(x1, y1), p(x2, y2),
                        strokeWidth = 2.6f * u, cap = StrokeCap.Round,
                    )
                }
                circle(12f, 12f, 6.6f)
                circle(12f, 12f, 2.6f)
            }
            DaisyIcon.Plus -> {
                line(12f, 5f, 12f, 19f)
                line(5f, 12f, 19f, 12f)
            }
            DaisyIcon.Search -> {
                circle(10.5f, 10.5f, 6.2f)
                line(15.2f, 15.2f, 20.5f, 20.5f)
            }
            DaisyIcon.Send -> {
                val path = Path().apply {
                    moveTo(4f * u, 12f * u)
                    lineTo(20f * u, 4.5f * u)
                    lineTo(15.5f * u, 19.5f * u)
                    lineTo(11.8f * u, 14.2f * u)
                    close()
                }
                drawPath(path, tint, style = stroke)
                line(11.8f, 14.2f, 20f, 4.5f, thin)
            }
            DaisyIcon.Paperclip -> {
                val path = Path().apply {
                    moveTo(19f * u, 11.5f * u)
                    lineTo(10.8f * u, 19.7f * u)
                    arcTo(
                        androidx.compose.ui.geometry.Rect(4.6f * u, 13.6f * u, 13f * u, 22f * u),
                        startAngleDegrees = 45f, sweepAngleDegrees = 200f, forceMoveTo = false,
                    )
                    lineTo(16.4f * u, 6.4f * u)
                    arcTo(
                        androidx.compose.ui.geometry.Rect(12.2f * u, 2.2f * u, 20.6f * u, 10.6f * u),
                        startAngleDegrees = -135f, sweepAngleDegrees = 200f, forceMoveTo = false,
                    )
                    lineTo(9.6f * u, 15.4f * u)
                }
                drawPath(path, tint, style = stroke)
            }
            DaisyIcon.Eye -> {
                val path = Path().apply {
                    moveTo(2.8f * u, 12f * u)
                    quadraticBezierTo(7.5f * u, 5.2f * u, 12f * u, 5.2f * u)
                    quadraticBezierTo(16.5f * u, 5.2f * u, 21.2f * u, 12f * u)
                    quadraticBezierTo(16.5f * u, 18.8f * u, 12f * u, 18.8f * u)
                    quadraticBezierTo(7.5f * u, 18.8f * u, 2.8f * u, 12f * u)
                    close()
                }
                drawPath(path, tint, style = stroke)
                circle(12f, 12f, 3.1f)
            }
            DaisyIcon.Ticket -> {
                val path = Path().apply {
                    moveTo(3.5f * u, 7f * u)
                    lineTo(20.5f * u, 7f * u)
                    lineTo(20.5f * u, 10.2f * u)
                    arcTo(
                        androidx.compose.ui.geometry.Rect(18.3f * u, 10.2f * u, 22.7f * u, 14.6f * u),
                        startAngleDegrees = -90f, sweepAngleDegrees = -180f, forceMoveTo = false,
                    )
                    lineTo(20.5f * u, 17f * u)
                    lineTo(3.5f * u, 17f * u)
                    lineTo(3.5f * u, 13.8f * u)
                    arcTo(
                        androidx.compose.ui.geometry.Rect(1.3f * u, 9.4f * u, 5.7f * u, 13.8f * u),
                        startAngleDegrees = 90f, sweepAngleDegrees = -180f, forceMoveTo = false,
                    )
                    close()
                }
                drawPath(path, tint, style = stroke)
                line(15.5f, 8.6f, 15.5f, 10.2f, thin)
                line(15.5f, 11.4f, 15.5f, 12.8f, thin)
                line(15.5f, 14f, 15.5f, 15.4f, thin)
            }
            DaisyIcon.Person -> {
                circle(12f, 8.2f, 3.8f)
                drawArc(
                    tint, startAngle = 180f, sweepAngle = 180f, useCenter = false,
                    topLeft = p(4.6f, 14.4f), size = Size(14.8f * u, 9.6f * u), style = stroke,
                )
            }
            DaisyIcon.Check -> {
                line(4.5f, 12.8f, 9.6f, 17.8f)
                line(9.6f, 17.8f, 19.5f, 6.2f)
            }
            DaisyIcon.Back -> {
                line(14.5f, 5f, 7.5f, 12f)
                line(7.5f, 12f, 14.5f, 19f)
            }
            DaisyIcon.ChevronRight -> {
                line(9.5f, 5f, 16.5f, 12f)
                line(16.5f, 12f, 9.5f, 19f)
            }
            DaisyIcon.Copy -> {
                roundRect(8.5f, 8.5f, 11.5f, 11.5f, 2.5f)
                val path = Path().apply {
                    moveTo(15.5f * u, 8.5f * u)
                    lineTo(15.5f * u, 6f * u)
                    quadraticBezierTo(15.5f * u, 4f * u, 13.5f * u, 4f * u)
                    lineTo(6f * u, 4f * u)
                    quadraticBezierTo(4f * u, 4f * u, 4f * u, 6f * u)
                    lineTo(4f * u, 13.5f * u)
                    quadraticBezierTo(4f * u, 15.5f * u, 6f * u, 15.5f * u)
                    lineTo(8.5f * u, 15.5f * u)
                }
                drawPath(path, tint, style = stroke)
            }
            DaisyIcon.At -> {
                circle(12f, 12f, 3.4f)
                drawArc(
                    tint, startAngle = -60f, sweepAngle = 300f, useCenter = false,
                    topLeft = p(4.2f, 4.2f), size = Size(15.6f * u, 15.6f * u), style = stroke,
                )
                line(15.4f, 9f, 15.4f, 15.6f)
                drawArc(
                    tint, startAngle = 0f, sweepAngle = 90f, useCenter = false,
                    topLeft = p(15.4f, 12.6f), size = Size(5.4f * u, 5.4f * u), style = stroke,
                )
            }
            DaisyIcon.Image -> {
                roundRect(3.5f, 5f, 17f, 14f, 2.5f)
                circle(8.6f, 10f, 1.7f, filled = true)
                val path = Path().apply {
                    moveTo(4.5f * u, 17.5f * u)
                    lineTo(10f * u, 12.4f * u)
                    lineTo(13.6f * u, 15.8f * u)
                    lineTo(16.4f * u, 13.2f * u)
                    lineTo(19.5f * u, 16.4f * u)
                }
                drawPath(path, tint, style = stroke)
            }
            DaisyIcon.Doc -> {
                val path = Path().apply {
                    moveTo(6.5f * u, 3.5f * u)
                    lineTo(14f * u, 3.5f * u)
                    lineTo(18f * u, 7.5f * u)
                    lineTo(18f * u, 20.5f * u)
                    quadraticBezierTo(18f * u, 21.5f * u, 17f * u, 21.5f * u)
                    lineTo(7.5f * u, 21.5f * u)
                    quadraticBezierTo(6.5f * u, 21.5f * u, 6.5f * u, 20.5f * u)
                    close()
                }
                drawPath(path, tint, style = stroke)
                line(14f, 3.5f, 14f, 7.5f, thin)
                line(14f, 7.5f, 18f, 7.5f, thin)
                line(9.4f, 12.4f, 15.2f, 12.4f, thin)
                line(9.4f, 15.8f, 15.2f, 15.8f, thin)
            }
            DaisyIcon.Logout -> {
                val path = Path().apply {
                    moveTo(14f * u, 4.5f * u)
                    lineTo(7f * u, 4.5f * u)
                    quadraticBezierTo(5f * u, 4.5f * u, 5f * u, 6.5f * u)
                    lineTo(5f * u, 17.5f * u)
                    quadraticBezierTo(5f * u, 19.5f * u, 7f * u, 19.5f * u)
                    lineTo(14f * u, 19.5f * u)
                }
                drawPath(path, tint, style = stroke)
                line(10.5f, 12f, 20f, 12f)
                line(16.4f, 8.2f, 20.2f, 12f)
                line(20.2f, 12f, 16.4f, 15.8f)
            }
            DaisyIcon.Refresh -> {
                drawArc(
                    tint, startAngle = -35f, sweepAngle = 285f, useCenter = false,
                    topLeft = p(4.6f, 4.6f), size = Size(14.8f * u, 14.8f * u), style = stroke,
                )
                line(19.6f, 3.6f, 19.9f, 8.4f)
                line(19.9f, 8.4f, 15.2f, 7.6f)
            }
            DaisyIcon.Close -> {
                line(6f, 6f, 18f, 18f)
                line(18f, 6f, 6f, 18f)
            }
            DaisyIcon.Expand -> {
                line(9f, 4f, 4f, 4f); line(4f, 4f, 4f, 9f)
                line(15f, 4f, 20f, 4f); line(20f, 4f, 20f, 9f)
                line(20f, 15f, 20f, 20f); line(20f, 20f, 15f, 20f)
                line(9f, 20f, 4f, 20f); line(4f, 20f, 4f, 15f)
            }
            DaisyIcon.Cpu -> {
                roundRect(6.5f, 6.5f, 11f, 11f, 2f)
                roundRect(10f, 10f, 4f, 4f, 1f)
                for (t in listOf(9f, 12f, 15f)) {
                    line(t, 3.2f, t, 6.5f, thin)
                    line(t, 17.5f, t, 20.8f, thin)
                    line(3.2f, t, 6.5f, t, thin)
                    line(17.5f, t, 20.8f, t, thin)
                }
            }
            DaisyIcon.Mic -> {
                roundRect(9f, 3f, 6f, 11f, 3f)
                drawArc(tint, 0f, 180f, false, p(5.5f, 8f), Size(13f*u, 11f*u), style = stroke)
                line(12f, 19f, 12f, 21.5f)
                line(8.5f, 21.5f, 15.5f, 21.5f)
            }
            DaisyIcon.Play -> {
                val path = Path().apply {
                    moveTo(8f*u, 5f*u); lineTo(19f*u, 12f*u); lineTo(8f*u, 19f*u); close()
                }
                drawPath(path, tint)
            }
            DaisyIcon.Pause -> {
                line(8.5f, 5f, 8.5f, 19f); line(15.5f, 5f, 15.5f, 19f)
            }
            DaisyIcon.Camera -> {
                roundRect(3f, 7.5f, 18f, 12f, 3f)
                val path = Path().apply {
                    moveTo(8.5f * u, 7.5f * u)
                    lineTo(10.2f * u, 4.8f * u)
                    lineTo(13.8f * u, 4.8f * u)
                    lineTo(15.5f * u, 7.5f * u)
                }
                drawPath(path, tint, style = stroke)
                circle(12f, 13.4f, 3.4f)
            }
        }
    }
}

/** Drawn daisy mark: blue petals, yellow core. Matches the iOS DaisyMark. */
@Composable
fun DaisyMark(modifier: Modifier = Modifier, size: Dp = 44.dp) {
    Canvas(modifier.size(size)) {
        val s = this.size.minDimension
        val center = Offset(this.size.width / 2f, this.size.height / 2f)
        for (i in 0 until 8) {
            rotate(degrees = i * 45f, pivot = center) {
                drawOval(
                    color = DaisyBlue.copy(alpha = if (i % 2 == 0) 1f else 0.72f),
                    topLeft = Offset(center.x - s * 0.12f, center.y - s * 0.45f),
                    size = Size(s * 0.24f, s * 0.38f),
                )
            }
        }
        drawCircle(DaisyYellow, radius = s * 0.15f, center = center)
        drawCircle(
            Color.White, radius = s * 0.15f, center = center,
            style = Stroke(width = s * 0.03f),
        )
    }
}
