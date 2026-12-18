package com.mtirao.personalfinancial.core.model

import java.math.BigDecimal
import java.time.DayOfWeek
import java.util.Locale

val DEFAULT_IMPULSIVE_CATEGORIES: List<ExpenseCategory> = listOf(
    ExpenseCategory.DINING,
    ExpenseCategory.SHOPPING,
    ExpenseCategory.ENTERTAINMENT,
)

data class NudgeTriggerTime(
    val day: String,
    val hour: Int,
    val minute: Int,
) {
    /** ISO/Java [DayOfWeek] for Android alarm/calendar scheduling. */
    val dayOfWeek: DayOfWeek?
        get() = when (day) {
            "Sunday" -> DayOfWeek.SUNDAY
            "Monday" -> DayOfWeek.MONDAY
            "Tuesday" -> DayOfWeek.TUESDAY
            "Wednesday" -> DayOfWeek.WEDNESDAY
            "Thursday" -> DayOfWeek.THURSDAY
            "Friday" -> DayOfWeek.FRIDAY
            "Saturday" -> DayOfWeek.SATURDAY
            else -> null
        }

    /** `java.util.Calendar` weekday integer (Sunday = 1 ... Saturday = 7). */
    val calendarWeekday: Int?
        get() = when (day) {
            "Sunday" -> 1
            "Monday" -> 2
            "Tuesday" -> 3
            "Wednesday" -> 4
            "Thursday" -> 5
            "Friday" -> 6
            "Saturday" -> 7
            else -> null
        }

    val formattedTime: String
        get() = String.format(Locale.US, "%02d:%02d", hour, minute)

    val displaySchedule: String
        get() = "$day at $formattedTime"
}

data class RiskCluster(
    val day: String,
    val category: ExpenseCategory,
    val hour: Int,
    val transactionCount: Int,
    val totalSpent: BigDecimal,
    val averageSpent: BigDecimal,
    val vulnerabilityScore: Double,
) {
    val id: String get() = "$day-${category.rawValue}-$hour"
}

data class NudgeGoal(
    val goalName: String,
    val targetAmount: BigDecimal,
    val currentAmount: BigDecimal,
    val rescuedCashTotal: BigDecimal,
    val currency: String,
    val targetCategories: List<ExpenseCategory>,
    val notificationsEnabled: Boolean,
    val progressPct: Int,
    val createdAt: String,
    val updatedAt: String,
)

data class UpsertNudgeGoalInput(
    val goalName: String,
    val targetAmount: BigDecimal,
    val currentAmount: BigDecimal? = null,
    val currency: String,
    val targetCategories: List<ExpenseCategory> = DEFAULT_IMPULSIVE_CATEGORIES,
    val notificationsEnabled: Boolean = true,
)

data class NudgePrediction(
    val loggedNudgeId: String,
    val calculatedAt: String,
    val currency: String,
    val analyzedExpensesCount: Int,
    val criticalDay: String,
    val criticalCategory: ExpenseCategory,
    val averageCriticalHour: Int,
    val vulnerabilityScore: Double,
    val estimatedSavings: BigDecimal,
    val triggerTime: NudgeTriggerTime,
    val suggestedMessage: String,
    val topClusters: List<RiskCluster>,
    val missingRates: List<String>,
)

enum class NudgeOutcome(val rawValue: String) {
    PENDING("pending"),
    AVOIDED("avoided"),
    SPENT("spent"),
    DISMISSED("dismissed"),
    ;

    companion object {
        fun fromRawValue(raw: String): NudgeOutcome =
            entries.firstOrNull { it.rawValue == raw } ?: PENDING
    }
}

enum class ResolveNudgeOutcome(val rawValue: String) {
    AVOIDED("avoided"),
    SPENT("spent"),
    DISMISSED("dismissed"),
}

data class NudgeLog(
    val id: String,
    val criticalDay: String,
    val criticalCategory: ExpenseCategory,
    val criticalHour: Int,
    val triggerTime: NudgeTriggerTime,
    val vulnerabilityScore: Double,
    val nudgeMessage: String,
    val estimatedSaved: BigDecimal,
    val currency: String,
    val outcome: NudgeOutcome,
    val actualSaved: BigDecimal?,
    val createdAt: String,
    val resolvedAt: String?,
)

data class ResolveNudgeInput(
    val outcome: ResolveNudgeOutcome,
    val actualSaved: BigDecimal? = null,
)

data class NudgeStats(
    val totalNudges: Int,
    val pendingCount: Int,
    val avoidedCount: Int,
    val spentCount: Int,
    val dismissedCount: Int,
    val avoidanceRatePct: Int,
    val rescuedCashTotal: BigDecimal,
    val currency: String,
)

data class NudgeDashboard(
    val goal: NudgeGoal?,
    val stats: NudgeStats,
    val recentNudges: List<NudgeLog>,
)

data class NudgeGoalDraft(
    val goalName: String = "",
    val targetText: String = "",
    val currentText: String = "0",
    val currency: String = "USD",
    val targetCategories: Set<ExpenseCategory> = DEFAULT_IMPULSIVE_CATEGORIES.toSet(),
    val notificationsEnabled: Boolean = true,
) {
    enum class Field { GOAL_NAME, TARGET_AMOUNT, CURRENT_AMOUNT, TARGET_CATEGORIES }

    fun validate(locale: Locale = Locale.getDefault()): Result<UpsertNudgeGoalInput> {
        val errors = mutableMapOf<Field, String>()

        val trimmedName = goalName.trim()
        when {
            trimmedName.isEmpty() -> errors[Field.GOAL_NAME] = "Give your savings goal a name"
            trimmedName.length > 80 -> errors[Field.GOAL_NAME] = "Keep it under 80 characters"
        }

        val target = ExpenseDraft.parseAmount(targetText, locale)
        if (target != null) {
            when {
                target <= BigDecimal.ZERO -> errors[Field.TARGET_AMOUNT] = "Must be more than 0"
                target > MAX_AMOUNT -> errors[Field.TARGET_AMOUNT] = "That amount is too large"
                !ExpenseDraft.hasAtMostTwoDecimals(target) -> errors[Field.TARGET_AMOUNT] = "Use at most 2 decimal places"
            }
        } else {
            errors[Field.TARGET_AMOUNT] = "Enter a target amount"
        }

        val current: BigDecimal? = if (currentText.trim().isEmpty()) {
            BigDecimal.ZERO
        } else {
            val parsed = ExpenseDraft.parseAmount(currentText, locale)
            if (parsed != null) {
                when {
                    parsed < BigDecimal.ZERO -> errors[Field.CURRENT_AMOUNT] = "Cannot be negative"
                    parsed > MAX_AMOUNT -> errors[Field.CURRENT_AMOUNT] = "That amount is too large"
                    !ExpenseDraft.hasAtMostTwoDecimals(parsed) -> errors[Field.CURRENT_AMOUNT] = "Use at most 2 decimal places"
                }
                parsed
            } else {
                errors[Field.CURRENT_AMOUNT] = "Enter a valid number"
                null
            }
        }

        if (targetCategories.isEmpty()) {
            errors[Field.TARGET_CATEGORIES] = "Select at least one category to monitor"
        }

        if (errors.isNotEmpty() || target == null || current == null) {
            return Result.failure(FieldValidationErrors(errors))
        }

        val orderedCats = ExpenseCategory.entries.filter { it in targetCategories }
        return Result.success(
            UpsertNudgeGoalInput(
                goalName = trimmedName,
                targetAmount = target,
                currentAmount = current,
                currency = currency,
                targetCategories = orderedCats,
                notificationsEnabled = notificationsEnabled,
            )
        )
    }

    companion object {
        private val MAX_AMOUNT = BigDecimal("1000000000000")

        fun fromGoal(goal: NudgeGoal, locale: Locale = Locale.getDefault()): NudgeGoalDraft =
            NudgeGoalDraft(
                goalName = goal.goalName,
                targetText = ExpenseDraft.format(goal.targetAmount, locale),
                currentText = ExpenseDraft.format(goal.currentAmount, locale),
                currency = goal.currency,
                targetCategories = goal.targetCategories.toSet(),
                notificationsEnabled = goal.notificationsEnabled,
            )
    }
}
