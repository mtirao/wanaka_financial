package com.mtirao.personalfinancial.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.mtirao.personalfinancial.core.model.MonthStats
import com.mtirao.personalfinancial.ui.theme.BrandEmerald
import com.mtirao.personalfinancial.ui.theme.BrandSky
import com.mtirao.personalfinancial.ui.theme.dayHeading
import com.mtirao.personalfinancial.ui.theme.mediumDate
import com.mtirao.personalfinancial.ui.theme.money
import com.mtirao.personalfinancial.ui.theme.tabular
import java.math.BigDecimal
import kotlin.math.roundToInt

data class ValueChartPoint(
    val day: String,
    val value: BigDecimal,
)

/**
 * Interactive line + emerald gradient area chart mirroring iOS `ValueLineChart.swift`.
 * Shows a dashed placeholder when fewer than 2 points exist.
 */
@Composable
fun ValueLineChart(
    points: List<ValueChartPoint>,
    currency: String,
    modifier: Modifier = Modifier,
) {
    if (points.size < 2) {
        val borderColor = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.30f)
        Box(
            modifier = modifier
                .fillMaxWidth()
                .height(110.dp),
            contentAlignment = Alignment.Center,
        ) {
            Canvas(modifier = Modifier.matchParentSize()) {
                drawRoundRect(
                    color = borderColor,
                    cornerRadius = CornerRadius(12.dp.toPx()),
                    style = Stroke(
                        width = 1.dp.toPx(),
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(12f, 12f)),
                    ),
                )
            }
            Text(
                text = "Add another valuation on a different date to see the trend.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 20.dp),
            )
        }
        return
    }

    var selectedIndex by remember(points) { mutableStateOf<Int?>(null) }
    val values = remember(points) { points.map { it.value.toDouble() } }
    val minVal = remember(values) { values.min() }
    val maxVal = remember(values) { values.max() }
    val range = (maxVal - minVal).takeIf { it > 0.0 } ?: 1.0
    val lineColor = MaterialTheme.colorScheme.primary
    val gridColor = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.7f)

    Column(modifier = modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        val activeIdx = selectedIndex
        if (activeIdx != null && activeIdx in points.indices) {
            val pt = points[activeIdx]
            Surface(
                shape = RoundedCornerShape(8.dp),
                color = MaterialTheme.colorScheme.surfaceVariant,
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(pt.day.mediumDate(), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Text(pt.value.money(currency), style = MaterialTheme.typography.labelMedium.tabular(), fontWeight = FontWeight.Bold)
                }
            }
        }

        Canvas(
            modifier = Modifier
                .fillMaxWidth()
                .height(180.dp)
                .pointerInput(points) {
                    detectTapGestures(
                        onTap = { offset ->
                            val idx = ((offset.x / size.width.coerceAtLeast(1)) * (points.size - 1))
                                .roundToInt()
                                .coerceIn(0, points.lastIndex)
                            selectedIndex = if (selectedIndex == idx) null else idx
                        },
                    )
                }
                .pointerInput(points) {
                    detectHorizontalDragGestures(
                        onDragEnd = { selectedIndex = null },
                        onDragCancel = { selectedIndex = null },
                    ) { change, _ ->
                        val idx = ((change.position.x / size.width.coerceAtLeast(1)) * (points.size - 1))
                            .roundToInt()
                            .coerceIn(0, points.lastIndex)
                        selectedIndex = idx
                    }
                },
        ) {
            val padTop = 12.dp.toPx()
            val padBottom = 12.dp.toPx()
            val chartHeight = (size.height - padTop - padBottom).coerceAtLeast(1f)
            val stepX = size.width / (points.size - 1).coerceAtLeast(1)

            // Subtle horizontal guide lines
            for (i in 0..2) {
                val y = padTop + chartHeight * (i / 2f)
                drawLine(gridColor, Offset(0f, y), Offset(size.width, y), strokeWidth = 1.dp.toPx())
            }

            val coords = points.indices.map { i ->
                val x = i * stepX
                val normalized = ((values[i] - minVal) / range).toFloat()
                val y = padTop + chartHeight * (1f - normalized)
                Offset(x, y)
            }

            val linePath = Path().apply {
                moveTo(coords.first().x, coords.first().y)
                for (i in 1 until coords.size) lineTo(coords[i].x, coords[i].y)
            }

            val fillPath = Path().apply {
                addPath(linePath)
                lineTo(coords.last().x, padTop + chartHeight)
                lineTo(coords.first().x, padTop + chartHeight)
                close()
            }

            drawPath(
                path = fillPath,
                brush = Brush.verticalGradient(
                    colors = listOf(lineColor.copy(alpha = 0.28f), lineColor.copy(alpha = 0.02f)),
                    startY = padTop,
                    endY = padTop + chartHeight,
                ),
            )
            drawPath(
                path = linePath,
                color = lineColor,
                style = Stroke(width = 2.5.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round),
            )

            val sel = selectedIndex
            if (sel != null && sel in coords.indices) {
                val c = coords[sel]
                drawLine(
                    color = lineColor.copy(alpha = 0.55f),
                    start = Offset(c.x, padTop),
                    end = Offset(c.x, padTop + chartHeight),
                    strokeWidth = 1.5.dp.toPx(),
                    pathEffect = PathEffect.dashPathEffect(floatArrayOf(8f, 8f)),
                )
                drawCircle(color = Color.White, radius = 6.dp.toPx(), center = c)
                drawCircle(color = lineColor, radius = 4.dp.toPx(), center = c)
            }
        }

        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text(
                text = points.first().day.mediumDate(),
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Text(
                text = points.last().day.mediumDate(),
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

/**
 * Interactive daily spend bar chart mirroring iOS `DailyChartView.swift`.
 * Tapping or dragging across bars highlights a day and shows its total.
 */
@Composable
fun DailySpendBarChart(
    stats: MonthStats,
    currency: String,
    modifier: Modifier = Modifier,
) {
    val dayCount = stats.month.dayCount
    val totals = remember(stats) {
        (1..dayCount).map { d ->
            val key = stats.month.day(d)
            key to (stats.byDay[key] ?: BigDecimal.ZERO)
        }
    }
    val maxVal = remember(totals) {
        totals.maxOfOrNull { it.second.toDouble() }?.takeIf { it > 0.0 } ?: 1.0
    }
    var selectedDay by remember(stats.month) { mutableStateOf<Int?>(null) }

    Column(modifier = modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        val sel = selectedDay
        if (sel != null && sel in 1..dayCount) {
            val (dayStr, amt) = totals[sel - 1]
            Surface(shape = RoundedCornerShape(8.dp), color = MaterialTheme.colorScheme.surfaceVariant) {
                Row(
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Text(dayStr.dayHeading(), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Text(amt.money(currency), style = MaterialTheme.typography.labelMedium.tabular(), fontWeight = FontWeight.Bold)
                }
            }
        } else {
            Text(
                text = "Tap or drag across bars to inspect a day",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }

        val barColor = BrandEmerald
        val selectedColor = BrandSky
        val emptyBarColor = MaterialTheme.colorScheme.surfaceVariant

        Canvas(
            modifier = Modifier
                .fillMaxWidth()
                .height(150.dp)
                .pointerInput(dayCount) {
                    detectTapGestures(
                        onTap = { offset ->
                            val idx = ((offset.x / size.width.coerceAtLeast(1)) * dayCount).toInt()
                                .coerceIn(0, dayCount - 1) + 1
                            selectedDay = if (selectedDay == idx) null else idx
                        },
                    )
                }
                .pointerInput(dayCount) {
                    detectHorizontalDragGestures(
                        onDragEnd = {},
                    ) { change, _ ->
                        val idx = ((change.position.x / size.width.coerceAtLeast(1)) * dayCount).toInt()
                            .coerceIn(0, dayCount - 1) + 1
                        selectedDay = idx
                    }
                },
        ) {
            val slotW = size.width / dayCount.toFloat()
            val barW = (slotW * 0.65f).coerceAtLeast(2.dp.toPx())
            val padTop = 8.dp.toPx()
            val chartH = (size.height - padTop).coerceAtLeast(1f)

            for (i in 0 until dayCount) {
                val value = totals[i].second.toDouble()
                val ratio = (value / maxVal).toFloat().coerceIn(0f, 1f)
                val x = i * slotW + (slotW - barW) / 2f
                val isSelected = selectedDay == (i + 1)

                if (value > 0.0) {
                    val h = (chartH * ratio).coerceAtLeast(4.dp.toPx())
                    drawRoundRect(
                        color = if (isSelected) selectedColor else barColor,
                        topLeft = Offset(x, size.height - h),
                        size = Size(barW, h),
                        cornerRadius = CornerRadius(3.dp.toPx()),
                    )
                } else {
                    val h = 3.dp.toPx()
                    drawRoundRect(
                        color = if (isSelected) selectedColor.copy(alpha = 0.4f) else emptyBarColor,
                        topLeft = Offset(x, size.height - h),
                        size = Size(barW, h),
                        cornerRadius = CornerRadius(2.dp.toPx()),
                    )
                }
            }
        }

        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text("1", style = MaterialTheme.typography.labelSmall.tabular(), color = MaterialTheme.colorScheme.onSurfaceVariant)
            Text("${dayCount / 2}", style = MaterialTheme.typography.labelSmall.tabular(), color = MaterialTheme.colorScheme.onSurfaceVariant)
            Text("$dayCount", style = MaterialTheme.typography.labelSmall.tabular(), color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}
