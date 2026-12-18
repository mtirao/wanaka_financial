package com.mtirao.personalfinancial.core.model

import java.math.BigDecimal
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.util.Locale

enum class ExperienceLevel(
    val rawValue: String,
    val label: String,
    val description: String,
) {
    BEGINNER("beginner", "Beginner", "New to investing"),
    INTERMEDIATE("intermediate", "Intermediate", "Some funds or shares"),
    ADVANCED("advanced", "Advanced", "Years of active investing"),
    ;

    companion object {
        fun fromRawValue(raw: String): ExperienceLevel =
            entries.firstOrNull { it.rawValue == raw } ?: BEGINNER
    }
}

enum class MarketDropReaction(
    val rawValue: String,
    val label: String,
    val description: String,
) {
    SELL_EVERYTHING("sell_everything", "Sell everything", "Get out before it gets worse"),
    SELL_SOME("sell_some", "Sell some", "Reduce the risk a little"),
    HOLD("hold", "Hold and wait", "Stay put until it recovers"),
    BUY_MORE("buy_more", "Buy more", "Prices are on sale"),
    ;

    companion object {
        fun fromRawValue(raw: String): MarketDropReaction =
            entries.firstOrNull { it.rawValue == raw } ?: HOLD
    }
}

enum class RiskTier(
    val rawValue: String,
    val label: String,
    val description: String,
    val fromScore: Int,
) {
    CONSERVATIVE(
        "conservative",
        "Conservative",
        "Protecting what you have matters most. Expect steady, modest growth with small swings.",
        0,
    ),
    MODERATE(
        "moderate",
        "Moderate",
        "Mostly stability, with some growth. Short-term drops should stay limited.",
        20,
    ),
    BALANCED(
        "balanced",
        "Balanced",
        "An even trade-off between growth and stability; ups and downs along the way.",
        40,
    ),
    GROWTH(
        "growth",
        "Growth",
        "Long-term growth comes first, accepting noticeable drops along the way.",
        60,
    ),
    AGGRESSIVE(
        "aggressive",
        "Aggressive",
        "Maximum long-term growth, riding out large and frequent swings.",
        80,
    ),
    ;

    companion object {
        fun fromRawValue(raw: String): RiskTier =
            entries.firstOrNull { it.rawValue == raw } ?: BALANCED
    }
}

data class FinancialCapacity(
    val timeHorizonYears: Int,
    val emergencyFundMonths: Int,
    val investableAmount: BigDecimal,
    val monthlyContribution: BigDecimal,
    val currency: String,
)

data class RiskTolerance(
    val experienceLevel: ExperienceLevel,
    val maxAcceptableLossPct: Int,
    val marketDropReaction: MarketDropReaction,
    val esgPreference: Boolean,
)

data class AllocationTarget(
    val equitiesPct: Int,
    val fixedIncomePct: Int,
    val alternativesPct: Int,
    val cashPct: Int,
) {
    data class Row(
        val id: String,
        val label: String,
        val description: String,
        val pct: Int,
    )

    /** Ranked largest first, matching React `AllocationCard` and iOS `AllocationTarget`. */
    val rankedRows: List<Row>
        get() = listOf(
            Row("equitiesPct", "Equities", "Shares and stock funds", equitiesPct),
            Row("fixedIncomePct", "Fixed income", "Bonds and bond funds", fixedIncomePct),
            Row("alternativesPct", "Alternatives", "Real estate, commodities, crypto", alternativesPct),
            Row("cashPct", "Cash", "Savings and money market", cashPct),
        ).sortedByDescending { it.pct }
}

data class AssessmentInput(
    val capacity: FinancialCapacity,
    val tolerance: RiskTolerance,
)

data class InvestorProfile(
    val capacity: FinancialCapacity,
    val tolerance: RiskTolerance,
    val capacityScore: Int,
    val toleranceScore: Int,
    val riskScore: Int,
    val riskTier: RiskTier,
    val targetAllocation: AllocationTarget,
    val createdAt: String,
    val updatedAt: String,
    val reviewDueAt: String,
    val reviewRequired: Boolean,
) {
    val scoringNote: String
        get() = when {
            capacityScore < toleranceScore ->
                "Your score is the lower of the two: your financial capacity sets the limit. A longer investment horizon or a bigger emergency fund would raise it."
            toleranceScore < capacityScore ->
                "Your score is the lower of the two: your comfort with risk sets it, even though your finances could handle more."
            else ->
                "Your score is the lower of the two; here they match."
        }
}

enum class InvestorProfileStanding {
    LOADING,
    UNKNOWN,
    MISSING,
    EXPIRED,
    DUE_SOON,
    CURRENT,
    ;

    val canRecord: Boolean
        get() = this != MISSING && this != EXPIRED
}

object InvestorProfilePolicy {
    const val REVIEW_REMINDER_DAYS: Long = 30L

    fun standing(
        profile: InvestorProfile?,
        isLoading: Boolean = false,
        loadFailed: Boolean = false,
        now: Instant = Instant.now(),
    ): InvestorProfileStanding {
        if (isLoading) return InvestorProfileStanding.LOADING
        if (loadFailed) return InvestorProfileStanding.UNKNOWN
        if (profile == null) return InvestorProfileStanding.MISSING
        val due = parseTimestamp(profile.reviewDueAt)
            ?: return if (profile.reviewRequired) InvestorProfileStanding.EXPIRED else InvestorProfileStanding.CURRENT
        if (profile.reviewRequired || !now.isBefore(due)) {
            return InvestorProfileStanding.EXPIRED
        }
        val remaining = Duration.between(now, due)
        if (remaining <= Duration.ofDays(REVIEW_REMINDER_DAYS)) {
            return InvestorProfileStanding.DUE_SOON
        }
        return InvestorProfileStanding.CURRENT
    }

    fun parseTimestamp(iso: String): Instant? = runCatching { Instant.parse(iso) }.getOrNull()

    fun formatReviewDate(iso: String, locale: Locale = Locale.getDefault()): String {
        val instant = parseTimestamp(iso) ?: return iso
        val localDate = instant.atZone(ZoneId.systemDefault()).toLocalDate()
        return localDate.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withLocale(locale))
    }
}

data class AssessmentDraft(
    val timeHorizonText: String = "",
    val emergencyFundText: String = "",
    val investableAmountText: String = "",
    val monthlyContributionText: String = "0",
    val currency: String = "USD",
    val experienceLevel: ExperienceLevel? = null,
    val maxAcceptableLossText: String = "",
    val marketDropReaction: MarketDropReaction? = null,
    val esgPreference: Boolean = false,
) {
    enum class Field {
        TIME_HORIZON_YEARS,
        EMERGENCY_FUND_MONTHS,
        INVESTABLE_AMOUNT,
        MONTHLY_CONTRIBUTION,
        CURRENCY,
        EXPERIENCE_LEVEL,
        MAX_ACCEPTABLE_LOSS_PCT,
        MARKET_DROP_REACTION,
    }

    fun validate(locale: Locale = Locale.getDefault()): Result<AssessmentInput> {
        val errors = mutableMapOf<Field, String>()

        val (horizonVal, horizonErr) = parseWholeNumber(timeHorizonText, 1, 60, "years")
        if (horizonErr != null) errors[Field.TIME_HORIZON_YEARS] = horizonErr

        val (emergencyVal, emergencyErr) = parseWholeNumber(emergencyFundText, 0, 120, "months")
        if (emergencyErr != null) errors[Field.EMERGENCY_FUND_MONTHS] = emergencyErr

        val (investableVal, investableErr) = parseMoney(investableAmountText, allowZero = false, locale = locale)
        if (investableErr != null) errors[Field.INVESTABLE_AMOUNT] = investableErr

        val (monthlyVal, monthlyErr) = parseMoney(monthlyContributionText, allowZero = true, locale = locale)
        if (monthlyErr != null) errors[Field.MONTHLY_CONTRIBUTION] = monthlyErr

        val trimmedCurrency = currency.trim()
        if (trimmedCurrency.length != 3) errors[Field.CURRENCY] = "Pick a currency"

        if (experienceLevel == null) errors[Field.EXPERIENCE_LEVEL] = "Pick your experience"

        val (maxLossVal, maxLossErr) = parseWholeNumber(maxAcceptableLossText, 0, 100, "%")
        if (maxLossErr != null) errors[Field.MAX_ACCEPTABLE_LOSS_PCT] = maxLossErr

        if (marketDropReaction == null) errors[Field.MARKET_DROP_REACTION] = "Pick what you would do"

        if (errors.isNotEmpty() ||
            horizonVal == null ||
            emergencyVal == null ||
            investableVal == null ||
            monthlyVal == null ||
            experienceLevel == null ||
            maxLossVal == null ||
            marketDropReaction == null
        ) {
            return Result.failure(FieldValidationErrors(errors))
        }

        return Result.success(
            AssessmentInput(
                capacity = FinancialCapacity(
                    timeHorizonYears = horizonVal,
                    emergencyFundMonths = emergencyVal,
                    investableAmount = investableVal,
                    monthlyContribution = monthlyVal,
                    currency = trimmedCurrency,
                ),
                tolerance = RiskTolerance(
                    experienceLevel = experienceLevel,
                    maxAcceptableLossPct = maxLossVal,
                    marketDropReaction = marketDropReaction,
                    esgPreference = esgPreference,
                ),
            )
        )
    }

    private fun parseWholeNumber(raw: String, min: Int, max: Int, unit: String): Pair<Int?, String?> {
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) return null to "Enter a number"
        val number = trimmed.toIntOrNull()
        if (number == null) {
            return if (trimmed.replace(",", ".").toDoubleOrNull() != null) {
                null to "Use a whole number"
            } else {
                null to "Enter a number"
            }
        }
        if (number < min) return null to "At least $min $unit"
        if (number > max) return null to "At most $max $unit"
        return number to null
    }

    private fun parseMoney(raw: String, allowZero: Boolean, locale: Locale): Pair<BigDecimal?, String?> {
        val trimmed = raw.trim()
        if (trimmed.startsWith("-") && ExpenseDraft.parseAmount(trimmed.drop(1), locale) != null) {
            return null to if (allowZero) "Can’t be negative" else "Must be more than 0"
        }
        val amount = ExpenseDraft.parseAmount(trimmed, locale) ?: return null to "Enter an amount"
        val tooLow = if (allowZero) amount < BigDecimal.ZERO else amount <= BigDecimal.ZERO
        if (tooLow) return null to if (allowZero) "Can’t be negative" else "Must be more than 0"
        if (amount > MAX_AMOUNT) return null to "That amount is too large"
        if (!ExpenseDraft.hasAtMostTwoDecimals(amount)) return null to "Use at most 2 decimal places"
        return amount to null
    }

    companion object {
        private val MAX_AMOUNT = BigDecimal("1000000000000")

        fun fromProfile(profile: InvestorProfile, locale: Locale = Locale.getDefault()): AssessmentDraft =
            AssessmentDraft(
                timeHorizonText = profile.capacity.timeHorizonYears.toString(),
                emergencyFundText = profile.capacity.emergencyFundMonths.toString(),
                investableAmountText = ExpenseDraft.format(profile.capacity.investableAmount, locale),
                monthlyContributionText = ExpenseDraft.format(profile.capacity.monthlyContribution, locale),
                currency = profile.capacity.currency,
                experienceLevel = profile.tolerance.experienceLevel,
                maxAcceptableLossText = profile.tolerance.maxAcceptableLossPct.toString(),
                marketDropReaction = profile.tolerance.marketDropReaction,
                esgPreference = profile.tolerance.esgPreference,
            )
    }
}
