package com.mtirao.personalfinancial.core.model

import java.time.LocalDate
import java.time.YearMonth
import java.time.format.DateTimeFormatter
import java.util.Locale

/**
 * Calendar dates as the backend sends them: `YYYY-MM-DD` strings meaning a local day
 * (never parsed as UTC midnight — same rule as the React and iOS apps).
 */
object CalendarDay {
    private val ISO_DATE: DateTimeFormatter = DateTimeFormatter.ISO_LOCAL_DATE

    fun string(date: LocalDate): String = date.format(ISO_DATE)

    fun parse(day: String): LocalDate? = runCatching { LocalDate.parse(day, ISO_DATE) }.getOrNull()

    fun today(now: LocalDate = LocalDate.now()): String = string(now)

    fun monthsAgo(months: Int, from: LocalDate = LocalDate.now()): String =
        string(from.minusMonths(months.toLong()))
}

/** A calendar month, identified like the React/iOS `?month=YYYY-MM`. */
data class Month(
    val year: Int,
    val month: Int,
) : Comparable<Month> {

    val yearMonth: YearMonth
        get() = YearMonth.of(year, month)

    val description: String
        get() = String.format(Locale.US, "%04d-%02d", year, month)

    val dayCount: Int
        get() = yearMonth.lengthOfMonth()

    val firstDay: String
        get() = "$description-01"

    val lastDay: String
        get() = String.format(Locale.US, "%s-%02d", description, dayCount)

    fun adding(months: Int): Month {
        val shifted = yearMonth.plusMonths(months.toLong())
        return Month(shifted.year, shifted.monthValue)
    }

    fun day(n: Int): String = String.format(Locale.US, "%s-%02d", description, n)

    fun contains(day: String): Boolean = day.startsWith("$description-")

    override fun compareTo(other: Month): Int =
        compareValuesBy(this, other, { it.year }, { it.month })

    override fun toString(): String = description

    companion object {
        fun fromDay(day: String): Month? {
            val parts = day.split("-")
            if (parts.size < 2) return null
            val y = parts[0].toIntOrNull() ?: return null
            val m = parts[1].toIntOrNull() ?: return null
            if (m !in 1..12) return null
            return Month(y, m)
        }

        fun current(today: LocalDate = LocalDate.now()): Month =
            Month(today.year, today.monthValue)
    }
}
