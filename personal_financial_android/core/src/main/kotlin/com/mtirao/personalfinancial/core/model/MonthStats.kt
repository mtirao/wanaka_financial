package com.mtirao.personalfinancial.core.model

import java.math.BigDecimal
import java.math.MathContext

/**
 * Everything the Expenses screen shows for one month — exact port of iOS `MonthStats`
 * and React `ExpensesPage`. Amounts are in `fx.base`; expenses in a currency without a rate
 * are excluded from totals and listed in [missingCurrencies].
 */
class MonthStats(
    val month: Month,
    allExpenses: List<Expense>,
    fx: FxRates,
    today: String = CalendarDay.today(),
) {
    data class CategoryTotal(
        val category: ExpenseCategory,
        val total: BigDecimal,
        val count: Int,
    )

    data class DayGroup(
        val day: String,
        val expenses: List<Expense>,
        val total: BigDecimal,
    )

    val isCurrentMonth: Boolean
    /** This month's expenses, newest first. */
    val expenses: List<Expense>
    val total: BigDecimal
    /**
     * Same days of last month for the current month (month to date), the whole previous month
     * otherwise; null when there was nothing to compare with.
     */
    val previousTotal: BigDecimal?
    val elapsedDays: Int
    val byDay: Map<String, BigDecimal>
    val categories: List<CategoryTotal>
    val days: List<DayGroup>
    val missingCurrencies: List<String>

    val dailyAverage: BigDecimal
        get() = if (elapsedDays > 0) total.divide(BigDecimal(elapsedDays), MathContext.DECIMAL128) else BigDecimal.ZERO

    val topCategory: CategoryTotal?
        get() = categories.firstOrNull()

    /** Relative change vs [previousTotal] (`0.25` = +25%). */
    val change: Double?
        get() {
            val prev = previousTotal ?: return null
            if (prev <= BigDecimal.ZERO) return null
            return total.subtract(prev).divide(prev, MathContext.DECIMAL128).toDouble()
        }

    init {
        val current = Month.fromDay(today) ?: month
        isCurrentMonth = month == current
        val todayNumber = today.takeLast(2).toIntOrNull() ?: 1

        val inMonth = allExpenses
            .filter { month.contains(it.date) }
            .sortedWith(compareByDescending<Expense> { it.date }.thenByDescending { it.createdAt })
        expenses = inMonth

        val missing = mutableSetOf<String>()
        fun converted(e: Expense): BigDecimal? {
            val value = fx.convert(e.amount, e.currency)
            if (value == null) missing.add(e.currency)
            return value
        }

        var sum = BigDecimal.ZERO
        val dayMap = mutableMapOf<String, BigDecimal>()
        val categoryMap = mutableMapOf<ExpenseCategory, Pair<BigDecimal, Int>>()
        for (e in inMonth) {
            val value = converted(e) ?: continue
            sum = sum.add(value)
            dayMap[e.date] = (dayMap[e.date] ?: BigDecimal.ZERO).add(value)
            val prev = categoryMap[e.category] ?: (BigDecimal.ZERO to 0)
            categoryMap[e.category] = prev.first.add(value) to (prev.second + 1)
        }
        total = sum
        byDay = dayMap.toMap()

        val previousMonth = month.adding(-1)
        val dayLimit = if (isCurrentMonth) todayNumber else 31
        val previous = allExpenses.filter {
            previousMonth.contains(it.date) && (it.date.takeLast(2).toIntOrNull() ?: 0) <= dayLimit
        }
        val previousSum = previous.mapNotNull(::converted).fold(BigDecimal.ZERO, BigDecimal::add)
        previousTotal = if (previous.isEmpty()) null else previousSum

        elapsedDays = if (isCurrentMonth) todayNumber else month.dayCount
        categories = categoryMap.entries
            .map { CategoryTotal(it.key, it.value.first, it.value.second) }
            .sortedWith(
                Comparator { a, b ->
                    val cmp = b.total.compareTo(a.total)
                    if (cmp != 0) cmp else a.category.rawValue.compareTo(b.category.rawValue)
                }
            )
        days = inMonth
            .groupBy { it.date }
            .map { (day, list) -> DayGroup(day = day, expenses = list, total = dayMap[day] ?: BigDecimal.ZERO) }
            .sortedByDescending { it.day }
        missingCurrencies = missing.sorted()
    }
}
