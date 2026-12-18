package com.mtirao.personalfinancial.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/**
 * Expense categories — same keys, order, and labels as the React and iOS apps
 * and `personal_financial_backend`.
 */
@Serializable
enum class ExpenseCategory(
    val rawValue: String,
    val label: String,
) {
    @SerialName("groceries")
    GROCERIES("groceries", "Supermarket"),

    @SerialName("dining")
    DINING("dining", "Eating out"),

    @SerialName("transportation")
    TRANSPORTATION("transportation", "Transportation"),

    @SerialName("entertainment")
    ENTERTAINMENT("entertainment", "Entertainment"),

    @SerialName("fitness")
    FITNESS("fitness", "Gym & sports"),

    @SerialName("housing")
    HOUSING("housing", "Rent & home"),

    @SerialName("utilities")
    UTILITIES("utilities", "Bills & utilities"),

    @SerialName("health")
    HEALTH("health", "Health"),

    @SerialName("shopping")
    SHOPPING("shopping", "Shopping"),

    @SerialName("education")
    EDUCATION("education", "Education"),

    @SerialName("travel")
    TRAVEL("travel", "Travel"),

    @SerialName("other")
    OTHER("other", "Other"),
    ;

    companion object {
        fun fromRawValue(raw: String): ExpenseCategory? =
            entries.firstOrNull { it.rawValue == raw }
    }
}
