package com.mtirao.personalfinancial.core.model

import java.math.BigDecimal
import java.math.RoundingMode
import java.text.DecimalFormat
import java.text.DecimalFormatSymbols
import java.time.LocalDate
import java.time.LocalTime
import java.util.Locale

/**
 * The add/edit expense form's state and validation rules — matches iOS `ExpenseDraft`
 * and React `expenseSchema` plus backend's "at most 2 decimal places".
 */
data class ExpenseDraft(
    val amountText: String = "",
    val currency: String = "USD",
    val category: ExpenseCategory = ExpenseCategory.GROCERIES,
    val date: LocalDate = LocalDate.now(),
    val includeTime: Boolean = false,
    val time: LocalTime = LocalTime.now(),
    val description: String = "",
) {
    enum class Field { AMOUNT, DATE, DESCRIPTION }

    fun validate(
        today: LocalDate = LocalDate.now(),
        locale: Locale = Locale.getDefault(),
    ): Result<ExpenseInput> {
        val errors = mutableMapOf<Field, String>()
        val amount = parseAmount(amountText, locale)
        if (amount != null) {
            when {
                amount <= BigDecimal.ZERO -> errors[Field.AMOUNT] = "Must be more than 0"
                amount > MAX_AMOUNT -> errors[Field.AMOUNT] = "That amount is too large"
                !hasAtMostTwoDecimals(amount) -> errors[Field.AMOUNT] = "Use at most 2 decimal places"
            }
        } else {
            errors[Field.AMOUNT] = "Enter an amount"
        }

        val day = CalendarDay.string(date)
        if (day > CalendarDay.string(today)) {
            errors[Field.DATE] = "Date can’t be in the future"
        }

        val trimmedDesc = description.trim()
        if (trimmedDesc.length > 120) {
            errors[Field.DESCRIPTION] = "Keep it under 120 characters"
        }

        if (errors.isNotEmpty() || amount == null) {
            return Result.failure(FieldValidationErrors(errors))
        }

        val spentTime = if (includeTime) formatTime(time) else null
        return Result.success(
            ExpenseInput(
                date = day,
                spentTime = spentTime,
                amount = amount,
                currency = currency,
                category = category,
                description = trimmedDesc.ifEmpty { null },
            )
        )
    }

    companion object {
        private val MAX_AMOUNT = BigDecimal("1000000000000")
        private val DECIMAL_REGEX = Regex("^(\\d+(\\.\\d*)?|\\.\\d+)$")

        fun fromExpense(expense: Expense, locale: Locale = Locale.getDefault()): ExpenseDraft {
            val parsedTime = expense.spentTime?.let(::parseTime)
            return ExpenseDraft(
                amountText = format(expense.amount, locale),
                currency = expense.currency,
                category = expense.category,
                date = CalendarDay.parse(expense.date) ?: LocalDate.now(),
                includeTime = parsedTime != null,
                time = parsedTime ?: LocalTime.now(),
                description = expense.description.orEmpty(),
            )
        }

        fun formatTime(time: LocalTime): String =
            String.format(Locale.US, "%02d:%02d", time.hour, time.minute)

        fun parseTime(hm: String): LocalTime? {
            val parts = hm.split(":")
            if (parts.size != 2) return null
            val h = parts[0].toIntOrNull() ?: return null
            val m = parts[1].toIntOrNull() ?: return null
            if (h !in 0..23 || m !in 0..59) return null
            return LocalTime.of(h, m)
        }

        /**
         * Accepts the locale's decimal separator ("12,50" in es/de/fr…) and also a dot ("12.50").
         * Spaces are ignored.
         */
        fun parseAmount(text: String, locale: Locale = Locale.getDefault()): BigDecimal? {
            var s = text.replace(" ", "").replace("\u00A0", "")
            if (s.isEmpty()) return null
            val sep = DecimalFormatSymbols.getInstance(locale).decimalSeparator
            if (sep != '.' && s.contains(sep)) {
                s = s.replace(".", "").replace(sep, '.')
            } else if (sep == '.') {
                s = s.replace(",", "")
            }
            if (!DECIMAL_REGEX.matches(s)) return null
            return runCatching { BigDecimal(s) }.getOrNull()
        }

        fun hasAtMostTwoDecimals(value: BigDecimal): Boolean {
            val scaled = value.multiply(BigDecimal(100))
            val rounded = scaled.setScale(0, RoundingMode.HALF_UP)
            return rounded.compareTo(scaled) == 0
        }

        fun format(value: BigDecimal, locale: Locale = Locale.getDefault()): String {
            val df = DecimalFormat("#.##", DecimalFormatSymbols.getInstance(locale)).apply {
                isGroupingUsed = false
                minimumFractionDigits = 0
                maximumFractionDigits = 2
            }
            return df.format(value)
        }
    }
}
