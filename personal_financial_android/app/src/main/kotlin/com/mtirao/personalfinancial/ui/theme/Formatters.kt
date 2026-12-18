package com.mtirao.personalfinancial.ui.theme

import com.mtirao.personalfinancial.core.model.CalendarDay
import com.mtirao.personalfinancial.core.model.Month
import java.math.BigDecimal
import java.text.NumberFormat
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.util.Currency
import java.util.Locale
import kotlin.math.abs

fun BigDecimal.money(currencyCode: String, locale: Locale = Locale.getDefault()): String {
    return runCatching {
        val nf = NumberFormat.getCurrencyInstance(locale)
        nf.currency = Currency.getInstance(currencyCode)
        nf.format(this)
    }.getOrElse {
        "$currencyCode ${setScale(2, java.math.RoundingMode.HALF_UP)}"
    }
}

fun BigDecimal.signedMoney(currencyCode: String, locale: Locale = Locale.getDefault()): String {
    val cmp = compareTo(BigDecimal.ZERO)
    if (cmp == 0) return money(currencyCode, locale)
    val prefix = if (cmp > 0) "+" else "-"
    return prefix + abs().money(currencyCode, locale)
}

/** `"Wed, Dec 2"` for a `YYYY-MM-DD` local day. */
fun String.dayHeading(locale: Locale = Locale.getDefault()): String {
    val date = CalendarDay.parse(this) ?: return this
    return date.format(DateTimeFormatter.ofPattern("EEE, MMM d", locale))
}

/** `"Dec 2, 2026"` for a `YYYY-MM-DD` local day. */
fun String.mediumDate(locale: Locale = Locale.getDefault()): String {
    val date = CalendarDay.parse(this) ?: return this
    return date.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withLocale(locale))
}

/** `"December 2026"` */
fun Month.title(locale: Locale = Locale.getDefault()): String {
    val date = CalendarDay.parse(firstDay) ?: return description
    return date.format(DateTimeFormatter.ofPattern("MMMM yyyy", locale))
}

/** `"December"` */
fun Month.shortName(locale: Locale = Locale.getDefault()): String {
    val date = CalendarDay.parse(firstDay) ?: return description
    return date.format(DateTimeFormatter.ofPattern("MMMM", locale))
}

fun formatPercent(ratio: Double, signed: Boolean = true): String {
    val pct = ratio * 100.0
    val sign = when {
        !signed -> ""
        pct > 0.0 -> "+"
        pct < 0.0 -> "-"
        else -> ""
    }
    val absPct = abs(pct)
    val formatted = if (absPct % 1.0 == 0.0) {
        String.format(Locale.US, "%.0f", absPct)
    } else {
        String.format(Locale.US, "%.1f", absPct)
    }
    return "$sign$formatted%"
}

fun formatCompactNumber(value: Double): String {
    val absVal = abs(value)
    return when {
        absVal >= 1_000_000_000 -> String.format(Locale.US, "%.1fB", value / 1_000_000_000)
        absVal >= 1_000_000 -> String.format(Locale.US, "%.1fM", value / 1_000_000)
        absVal >= 1_000 -> String.format(Locale.US, "%.1fK", value / 1_000)
        else -> String.format(Locale.US, "%.0f", value)
    }
}
