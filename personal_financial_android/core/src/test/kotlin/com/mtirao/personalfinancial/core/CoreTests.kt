package com.mtirao.personalfinancial.core

import com.mtirao.personalfinancial.core.model.CalendarDay
import com.mtirao.personalfinancial.core.model.Expense
import com.mtirao.personalfinancial.core.model.ExpenseCategory
import com.mtirao.personalfinancial.core.model.ExpenseDraft
import com.mtirao.personalfinancial.core.model.FieldValidationErrors
import com.mtirao.personalfinancial.core.model.FxRates
import com.mtirao.personalfinancial.core.model.Month
import com.mtirao.personalfinancial.core.model.MonthStats
import com.mtirao.personalfinancial.core.model.Profile
import com.mtirao.personalfinancial.core.model.numericEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.math.BigDecimal
import java.time.LocalDate
import java.time.LocalTime
import java.util.Locale

class CoreTests {
    @Test
    fun calendarDayAndMonthArithmetic() {
        val day = LocalDate.of(2026, 2, 15)
        assertEquals("2026-02-15", CalendarDay.string(day))
        assertEquals(day, CalendarDay.parse("2026-02-15"))
        assertEquals("2025-11-15", CalendarDay.monthsAgo(3, from = day))

        val jan = Month(2026, 1)
        assertEquals(Month(2025, 12), jan.adding(-1))
        assertEquals(Month(2026, 2), jan.adding(1))
        assertEquals(28, Month(2026, 2).dayCount)
        assertEquals(29, Month(2024, 2).dayCount)
        assertEquals("2026-02-01", Month(2026, 2).firstDay)
        assertEquals("2026-02-28", Month(2026, 2).lastDay)
        assertTrue(Month(2026, 2).contains("2026-02-14"))
    }

    @Test
    fun fxConversionAndMissingRates() {
        val fx = FxRates(base = "USD", asOf = "2026-12-01", source = "sample", rates = mapOf("EUR" to 0.8))
        assertTrue(fx.convert(BigDecimal("100"), "USD")!!.numericEquals(BigDecimal("100")))
        assertTrue(fx.convert(BigDecimal("80"), "EUR")!!.numericEquals(BigDecimal("100")))
        assertNull(fx.convert(BigDecimal("10"), "XYZ"))
    }

    @Test
    fun monthStatsComputesTotalsComparisonAndCategories() {
        val fx = FxRates(base = "USD", asOf = "2026-12-10", source = "sample", rates = mapOf("EUR" to 0.5))
        val expenses = listOf(
            Expense(
                id = "1", date = "2026-12-05", amount = BigDecimal("50"), currency = "USD",
                category = ExpenseCategory.GROCERIES, description = "Market",
                createdAt = "2026-12-05T10:00:00Z", updatedAt = "2026-12-05T10:00:00Z",
            ),
            Expense(
                id = "2", date = "2026-12-05", amount = BigDecimal("25"), currency = "EUR",
                category = ExpenseCategory.DINING, description = "Dinner",
                createdAt = "2026-12-05T20:00:00Z", updatedAt = "2026-12-05T20:00:00Z",
            ),
            Expense(
                id = "3", date = "2026-12-06", amount = BigDecimal("10"), currency = "ZZZ",
                category = ExpenseCategory.OTHER, description = null,
                createdAt = "2026-12-06T08:00:00Z", updatedAt = "2026-12-06T08:00:00Z",
            ),
            // Previous month within MTD window (<= day 10)
            Expense(
                id = "4", date = "2026-11-08", amount = BigDecimal("80"), currency = "USD",
                category = ExpenseCategory.GROCERIES, description = null,
                createdAt = "2026-11-08T10:00:00Z", updatedAt = "2026-11-08T10:00:00Z",
            ),
            // Previous month after MTD window (day 15 > 10 -> excluded for current month)
            Expense(
                id = "5", date = "2026-11-15", amount = BigDecimal("200"), currency = "USD",
                category = ExpenseCategory.GROCERIES, description = null,
                createdAt = "2026-11-15T10:00:00Z", updatedAt = "2026-11-15T10:00:00Z",
            ),
        )

        val stats = MonthStats(Month(2026, 12), expenses, fx, today = "2026-12-10")
        assertTrue(stats.isCurrentMonth)
        assertTrue(stats.total.numericEquals(BigDecimal("100")))
        assertTrue(stats.previousTotal!!.numericEquals(BigDecimal("80")))
        assertEquals(0.25, stats.change!!, 1e-6)
        assertEquals(10, stats.elapsedDays)
        assertTrue(stats.dailyAverage.numericEquals(BigDecimal("10")))
        assertEquals(listOf("ZZZ"), stats.missingCurrencies)
        assertEquals(2, stats.categories.size)
        assertEquals(ExpenseCategory.DINING, stats.topCategory?.category) // tie broken alphabetically by rawValue ("dining" < "groceries")
    }

    @Test
    fun expenseDraftValidationAndLocaleParsing() {
        val today = LocalDate.of(2026, 12, 15)
        assertTrue(ExpenseDraft.parseAmount("12,50", Locale.forLanguageTag("es-ES"))!!.numericEquals(BigDecimal("12.50")))
        assertTrue(ExpenseDraft.parseAmount("12.50", Locale.US)!!.numericEquals(BigDecimal("12.50")))

        val invalid = ExpenseDraft(
            amountText = "12.345",
            currency = "USD",
            category = ExpenseCategory.DINING,
            date = today.plusDays(1),
            description = "a".repeat(121),
        ).validate(today = today, locale = Locale.US)

        assertTrue(invalid.isFailure)
        val fields = (invalid.exceptionOrNull() as FieldValidationErrors).fields
        assertEquals("Use at most 2 decimal places", fields[ExpenseDraft.Field.AMOUNT])
        assertEquals("Date can’t be in the future", fields[ExpenseDraft.Field.DATE])
        assertEquals("Keep it under 120 characters", fields[ExpenseDraft.Field.DESCRIPTION])

        val valid = ExpenseDraft(
            amountText = "19.95",
            currency = "EUR",
            category = ExpenseCategory.GROCERIES,
            date = today,
            includeTime = true,
            time = LocalTime.of(14, 5),
            description = "  Fresh veggies  ",
        ).validate(today = today, locale = Locale.US)

        assertTrue(valid.isSuccess)
        val input = valid.getOrThrow()
        assertEquals("2026-12-15", input.date)
        assertEquals("14:05", input.spentTime)
        assertTrue(input.amount.numericEquals(BigDecimal("19.95")))
        assertEquals("Fresh veggies", input.description)
    }

    @Test
    fun profileInitialsAndDisplayName() {
        val p = Profile(firstname = "Ada", lastname = "Lovelace")
        assertEquals("Ada Lovelace", Profile.displayName(p, "ada"))
        assertEquals("AL", Profile.initials("Ada Lovelace"))
        assertEquals("fallback", Profile.displayName(Profile(), "fallback"))
        assertNotNull(ExpenseDraft.parseTime("09:30"))
    }
}
