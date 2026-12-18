package com.mtirao.personalfinancial.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import java.math.BigDecimal
import java.text.DecimalFormat
import java.text.DecimalFormatSymbols
import java.time.LocalDate
import java.util.Locale

@Serializable
enum class AssetKind(
    val rawValue: String,
    val singular: String,
    val plural: String,
    val title: String,
    val valueNoun: String,
    val capitalizedValueNoun: String,
    val createDescription: String,
    val namePlaceholder: String,
    val notesPlaceholder: String,
    val valuationNotePlaceholder: String,
) {
    @SerialName("asset")
    ASSET(
        rawValue = "asset",
        singular = "asset",
        plural = "assets",
        title = "Assets",
        valueNoun = "value",
        capitalizedValueNoun = "Value",
        createDescription = "Anything you own that has value: cash, accounts, stocks, a car, a house…",
        namePlaceholder = "e.g. Toyota Corolla, Savings account",
        notesPlaceholder = "Plate, broker, account number…",
        valuationNotePlaceholder = "e.g. Appraisal, monthly statement",
    ),

    @SerialName("liability")
    LIABILITY(
        rawValue = "liability",
        singular = "debt",
        plural = "debts",
        title = "Debts",
        valueNoun = "balance",
        capitalizedValueNoun = "Balance",
        createDescription = "Anything you owe: a mortgage, loans, credit card balances…",
        namePlaceholder = "e.g. Home mortgage, Visa card",
        notesPlaceholder = "Lender, interest rate, end date…",
        valuationNotePlaceholder = "e.g. Monthly payment, statement",
    ),
    ;

    companion object {
        fun fromRawValue(raw: String): AssetKind? = entries.firstOrNull { it.rawValue == raw }
    }
}

@Serializable
enum class AssetCategory(
    val rawValue: String,
    val label: String,
    val kind: AssetKind,
) {
    // Owned
    @SerialName("cash")
    CASH("cash", "Cash", AssetKind.ASSET),

    @SerialName("bank_account")
    BANK_ACCOUNT("bank_account", "Bank account", AssetKind.ASSET),

    @SerialName("equity")
    EQUITY("equity", "Stocks & equity", AssetKind.ASSET),

    @SerialName("crypto")
    CRYPTO("crypto", "Crypto", AssetKind.ASSET),

    @SerialName("retirement")
    RETIREMENT("retirement", "Retirement fund", AssetKind.ASSET),

    @SerialName("real_estate")
    REAL_ESTATE("real_estate", "Real estate", AssetKind.ASSET),

    @SerialName("vehicle")
    VEHICLE("vehicle", "Vehicle", AssetKind.ASSET),

    @SerialName("other")
    OTHER("other", "Other", AssetKind.ASSET),

    // Debts
    @SerialName("mortgage")
    MORTGAGE("mortgage", "Mortgage", AssetKind.LIABILITY),

    @SerialName("car_loan")
    CAR_LOAN("car_loan", "Car loan", AssetKind.LIABILITY),

    @SerialName("personal_loan")
    PERSONAL_LOAN("personal_loan", "Personal loan", AssetKind.LIABILITY),

    @SerialName("credit_card")
    CREDIT_CARD("credit_card", "Credit card", AssetKind.LIABILITY),

    @SerialName("student_loan")
    STUDENT_LOAN("student_loan", "Student loan", AssetKind.LIABILITY),

    @SerialName("other_debt")
    OTHER_DEBT("other_debt", "Other debt", AssetKind.LIABILITY),
    ;

    companion object {
        val ownedCases: List<AssetCategory> = listOf(
            CASH, BANK_ACCOUNT, EQUITY, CRYPTO, RETIREMENT, REAL_ESTATE, VEHICLE, OTHER,
        )

        val debtCases: List<AssetCategory> = listOf(
            MORTGAGE, CAR_LOAN, PERSONAL_LOAN, CREDIT_CARD, STUDENT_LOAN, OTHER_DEBT,
        )

        fun cases(forKind: AssetKind): List<AssetCategory> = when (forKind) {
            AssetKind.ASSET -> ownedCases
            AssetKind.LIABILITY -> debtCases
        }

        fun fromRawValue(raw: String): AssetCategory? =
            entries.firstOrNull { it.rawValue == raw }
    }
}

@Serializable
data class Asset(
    val id: String,
    val kind: AssetKind,
    val name: String,
    val category: AssetCategory,
    val currency: String,
    val notes: String? = null,
    @Serializable(with = BigDecimalSerializer::class)
    val quantity: BigDecimal? = null,
    @Serializable(with = BigDecimalSerializer::class)
    val currentValue: BigDecimal,
    val currentValueDate: String,
    @Serializable(with = BigDecimalSerializer::class)
    val previousValue: BigDecimal? = null,
    val createdAt: String,
    val updatedAt: String,
) {
    /** Position multiplier: [quantity] for equity assets when set, otherwise 1. */
    val effectiveQuantity: BigDecimal
        get() = if (category == AssetCategory.EQUITY) quantity ?: BigDecimal.ONE else BigDecimal.ONE

    /** Total position value for an individual valuation (`unitValue * quantity` for equities). */
    fun totalValue(unitValue: BigDecimal): BigDecimal {
        val qty = if (category == AssetCategory.EQUITY) quantity else null
        return if (qty != null) unitValue.multiply(qty).roundedToCurrency() else unitValue
    }

    val totalCurrentValue: BigDecimal
        get() = totalValue(currentValue)

    val totalPreviousValue: BigDecimal?
        get() = previousValue?.let(::totalValue)
}

@Serializable
data class Valuation(
    val id: String,
    val assetId: String,
    @Serializable(with = BigDecimalSerializer::class)
    val value: BigDecimal,
    val valuedAt: String,
    val note: String? = null,
    val createdAt: String,
)

data class CreateAssetInput(
    val kind: AssetKind,
    val name: String,
    val category: AssetCategory,
    val currency: String,
    val notes: String? = null,
    val quantity: BigDecimal? = null,
    val value: BigDecimal,
    val valuedAt: String,
)

data class UpdateAssetInput(
    val name: String,
    val category: AssetCategory,
    val notes: String? = null,
    val quantity: BigDecimal? = null,
)

data class CreateValuationInput(
    val value: BigDecimal,
    val valuedAt: String,
    val note: String? = null,
)

enum class NetWorthRange(val rawValue: String, val label: String, val months: Int?) {
    THREE_MONTHS("3m", "3M", 3),
    ONE_YEAR("1y", "1Y", 12),
    ALL("all", "All", null),
}

data class NetWorthPoint(
    val date: String,
    val assets: BigDecimal,
    val liabilities: BigDecimal,
    val expenses: BigDecimal = BigDecimal.ZERO,
    val netWorth: BigDecimal,
)

data class CategoryTotal(
    val kind: AssetKind,
    val category: AssetCategory,
    val value: BigDecimal,
    val count: Int,
) {
    val id: String get() = "${kind.rawValue}.${category.rawValue}"
}

data class FxInfo(
    val asOf: String,
    val source: String,
)

data class NetWorthSummary(
    val currency: String,
    val asOf: String?,
    val totalAssets: BigDecimal,
    val totalLiabilities: BigDecimal,
    val totalExpenses: BigDecimal = BigDecimal.ZERO,
    val netWorth: BigDecimal,
    val assetCount: Int,
    val liabilityCount: Int,
    val expenseCount: Int = 0,
    val byCategory: List<CategoryTotal>,
    val history: List<NetWorthPoint>,
    val missingRates: List<String>,
    val fx: FxInfo,
) {
    /**
     * Points inside [range]. The latest point before the cutoff is carried in at the cutoff
     * date so the chart starts where net worth actually stood on that date.
     */
    fun sliceHistory(range: NetWorthRange, today: LocalDate = LocalDate.now()): List<NetWorthPoint> {
        val months = range.months ?: return history
        val cutoff = CalendarDay.monthsAgo(months, from = today)
        val before = history.lastOrNull { it.date < cutoff }
        val inside = history.filter { it.date >= cutoff }
        return if (before != null && inside.firstOrNull()?.date != cutoff) {
            listOf(before.copy(date = cutoff)) + inside
        } else {
            inside
        }
    }
}

private object HoldingValidation {
    val MAX_VALUE = BigDecimal("1000000000000000") // 1e15
    val MAX_QUANTITY = BigDecimal("1000000000000") // 1e12
    val QUANTITY_REGEX = Regex("^\\d+(\\.\\d{1,6})?$")

    fun validateName(raw: String): String? {
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) return "Give it a name"
        if (trimmed.length > 80) return "Keep it under 80 characters"
        return null
    }

    fun validateNotes(raw: String): String? {
        if (raw.trim().length > 500) return "Keep it under 500 characters"
        return null
    }

    fun validateQuantity(text: String, category: AssetCategory, locale: Locale): Pair<BigDecimal?, String?> {
        if (category != AssetCategory.EQUITY) return null to null
        val trimmed = text.trim()
        if (trimmed.isEmpty()) return null to null
        val sep = DecimalFormatSymbols.getInstance(locale).decimalSeparator
        val normalized = trimmed
            .replace(" ", "")
            .replace(sep, '.')
            .replace(',', '.')
        val parsed = if (QUANTITY_REGEX.matches(normalized)) runCatching { BigDecimal(normalized) }.getOrNull() else null
        if (parsed == null || parsed <= BigDecimal.ZERO || parsed > MAX_QUANTITY) {
            return null to "Enter a positive number (up to 6 decimals)"
        }
        return parsed to null
    }

    fun validateValue(text: String, locale: Locale): Pair<BigDecimal?, String?> {
        val trimmed = text.trim()
        if (trimmed.startsWith("-")) {
            val unsigned = trimmed.drop(1)
            if (ExpenseDraft.parseAmount(unsigned, locale) != null) {
                return null to "Can’t be negative"
            }
        }
        val value = ExpenseDraft.parseAmount(trimmed, locale) ?: return null to "Enter a value"
        if (value < BigDecimal.ZERO) return null to "Can’t be negative"
        if (value > MAX_VALUE) return null to "That value is too large"
        return value to null
    }

    fun validateDate(date: LocalDate, today: LocalDate): Pair<String, String?> {
        val day = CalendarDay.string(date)
        return if (day > CalendarDay.string(today)) {
            day to "Date can’t be in the future"
        } else {
            day to null
        }
    }

    fun emptyToNull(raw: String): String? = raw.trim().ifEmpty { null }
}

data class CreateAssetDraft(
    val kind: AssetKind,
    val name: String = "",
    val category: AssetCategory = AssetCategory.cases(kind).first(),
    val currency: String = "USD",
    val notes: String = "",
    val quantityText: String = "",
    val valueText: String = "",
    val valuedAt: LocalDate = LocalDate.now(),
) {
    enum class Field { NAME, CATEGORY, CURRENCY, QUANTITY, VALUE, VALUED_AT, NOTES }

    fun validate(
        today: LocalDate = LocalDate.now(),
        locale: Locale = Locale.getDefault(),
    ): Result<CreateAssetInput> {
        val errors = mutableMapOf<Field, String>()
        HoldingValidation.validateName(name)?.let { errors[Field.NAME] = it }
        if (category.kind != kind) errors[Field.CATEGORY] = "Pick a category"
        val trimmedCurrency = currency.trim()
        if (trimmedCurrency.length != 3) errors[Field.CURRENCY] = "Pick a currency"
        val (quantity, quantityError) = HoldingValidation.validateQuantity(quantityText, category, locale)
        if (quantityError != null) errors[Field.QUANTITY] = quantityError
        val (value, valueError) = HoldingValidation.validateValue(valueText, locale)
        if (valueError != null) errors[Field.VALUE] = valueError
        val (day, dateError) = HoldingValidation.validateDate(valuedAt, today)
        if (dateError != null) errors[Field.VALUED_AT] = dateError
        HoldingValidation.validateNotes(notes)?.let { errors[Field.NOTES] = it }

        if (errors.isNotEmpty() || value == null) {
            return Result.failure(FieldValidationErrors(errors))
        }
        return Result.success(
            CreateAssetInput(
                kind = kind,
                name = name.trim(),
                category = category,
                currency = trimmedCurrency,
                notes = HoldingValidation.emptyToNull(notes),
                quantity = quantity,
                value = value,
                valuedAt = day,
            )
        )
    }
}

data class UpdateAssetDraft(
    val kind: AssetKind,
    val name: String,
    val category: AssetCategory,
    val notes: String,
    val quantityText: String,
) {
    enum class Field { NAME, CATEGORY, QUANTITY, NOTES }

    fun validate(locale: Locale = Locale.getDefault()): Result<UpdateAssetInput> {
        val errors = mutableMapOf<Field, String>()
        HoldingValidation.validateName(name)?.let { errors[Field.NAME] = it }
        if (category.kind != kind) errors[Field.CATEGORY] = "Pick a category"
        val (quantity, quantityError) = HoldingValidation.validateQuantity(quantityText, category, locale)
        if (quantityError != null) errors[Field.QUANTITY] = quantityError
        HoldingValidation.validateNotes(notes)?.let { errors[Field.NOTES] = it }

        if (errors.isNotEmpty()) return Result.failure(FieldValidationErrors(errors))
        return Result.success(
            UpdateAssetInput(
                name = name.trim(),
                category = category,
                notes = HoldingValidation.emptyToNull(notes),
                quantity = quantity,
            )
        )
    }

    companion object {
        fun fromAsset(asset: Asset): UpdateAssetDraft = UpdateAssetDraft(
            kind = asset.kind,
            name = asset.name,
            category = asset.category,
            notes = asset.notes.orEmpty(),
            quantityText = asset.quantity?.stripTrailingZeros()?.toPlainString().orEmpty(),
        )
    }
}

data class ValuationDraft(
    val valueText: String = "",
    val valuedAt: LocalDate = LocalDate.now(),
    val note: String = "",
) {
    enum class Field { VALUE, VALUED_AT, NOTE }

    fun validate(
        today: LocalDate = LocalDate.now(),
        locale: Locale = Locale.getDefault(),
    ): Result<CreateValuationInput> {
        val errors = mutableMapOf<Field, String>()
        val (value, valueError) = HoldingValidation.validateValue(valueText, locale)
        if (valueError != null) errors[Field.VALUE] = valueError
        val (day, dateError) = HoldingValidation.validateDate(valuedAt, today)
        if (dateError != null) errors[Field.VALUED_AT] = dateError
        HoldingValidation.validateNotes(note)?.let { errors[Field.NOTE] = it }

        if (errors.isNotEmpty() || value == null) {
            return Result.failure(FieldValidationErrors(errors))
        }
        return Result.success(
            CreateValuationInput(
                value = value,
                valuedAt = day,
                note = HoldingValidation.emptyToNull(note),
            )
        )
    }
}

fun BigDecimal.sharesLabel(locale: Locale = Locale.getDefault()): String {
    val df = DecimalFormat("#,##0.######", DecimalFormatSymbols.getInstance(locale)).apply {
        minimumFractionDigits = 0
        maximumFractionDigits = 6
    }
    val unit = if (this.compareTo(BigDecimal.ONE) == 0) "share" else "shares"
    return "${df.format(this)} $unit"
}
