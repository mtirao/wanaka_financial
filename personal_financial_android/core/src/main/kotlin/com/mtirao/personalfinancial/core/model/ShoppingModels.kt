package com.mtirao.personalfinancial.core.model

import java.math.BigDecimal
import java.math.RoundingMode
import java.text.DecimalFormat
import java.text.DecimalFormatSymbols
import java.util.Locale

enum class PricingUnit(
    val rawValue: String,
    val label: String,
    val kgFactor: Double?,
) {
    UNIT("unit", "Unit / Each", null),
    KG("kg", "Kilogram (kg)", 1.0),
    G("g", "Gram (g)", 0.001),
    LB("lb", "Pound (lb)", 0.45359237),
    OZ("oz", "Ounce (oz)", 0.028349523125),
    ;

    val shortLabel: String get() = rawValue
    val isWeight: Boolean get() = this != UNIT

    companion object {
        fun fromRawValue(raw: String): PricingUnit =
            entries.firstOrNull { it.rawValue == raw } ?: UNIT
    }
}

enum class ShoppingListStatus(val rawValue: String) {
    OPEN("open"),
    COMPLETED("completed"),
    ;

    companion object {
        fun fromRawValue(raw: String): ShoppingListStatus =
            entries.firstOrNull { it.rawValue == raw } ?: OPEN
    }
}

data class Store(
    val id: String,
    val name: String,
    val address: String? = null,
    val latitude: Double? = null,
    val longitude: Double? = null,
    val createdAt: String,
    val updatedAt: String,
) {
    val hasCoordinates: Boolean get() = latitude != null && longitude != null
}

data class StoreInput(
    val name: String,
    val address: String? = null,
    val latitude: Double? = null,
    val longitude: Double? = null,
)

data class Product(
    val id: String,
    val name: String,
    val brand: String? = null,
    val presentation: String? = null,
    val defaultUnit: PricingUnit,
    val createdAt: String,
    val updatedAt: String,
) {
    val subtitle: String?
        get() {
            val parts = listOfNotNull(
                brand?.trim()?.ifEmpty { null },
                presentation?.trim()?.ifEmpty { null },
            )
            return if (parts.isEmpty()) null else parts.joinToString(" · ")
        }
}

data class ProductInput(
    val name: String,
    val brand: String? = null,
    val presentation: String? = null,
    val defaultUnit: PricingUnit = PricingUnit.UNIT,
)

data class ShoppingListItem(
    val id: String,
    val shoppingListId: String,
    val product: Product,
    val unit: PricingUnit,
    val quantity: BigDecimal,
    val unitPrice: BigDecimal?,
    val totalPrice: BigDecimal?,
    val purchased: Boolean,
    val notes: String?,
    val position: Int,
    val createdAt: String,
    val updatedAt: String,
)

data class CreateShoppingItemInput(
    val productId: String,
    val unit: PricingUnit? = null,
    val quantity: BigDecimal = BigDecimal.ONE,
    val unitPrice: BigDecimal? = null,
    val totalPrice: BigDecimal? = null,
    val purchased: Boolean = false,
    val notes: String? = null,
)

data class UpdateShoppingItemInput(
    val unit: PricingUnit,
    val quantity: BigDecimal,
    val unitPrice: BigDecimal?,
    val totalPrice: BigDecimal?,
    val purchased: Boolean,
    val notes: String?,
)

data class ShoppingListSummary(
    val id: String,
    val store: Store,
    val title: String?,
    val shoppingDate: String,
    val currency: String,
    val category: ExpenseCategory,
    val status: ShoppingListStatus,
    val expenseId: String?,
    val itemCount: Int,
    val purchasedCount: Int,
    val totalAmount: BigDecimal,
    val createdAt: String,
    val updatedAt: String,
    val completedAt: String?,
) {
    val displayTitle: String
        get() = if (!title.isNullOrEmpty()) "${store.name} — $title" else store.name
}

data class ShoppingListDetail(
    val id: String,
    val store: Store,
    val title: String?,
    val shoppingDate: String,
    val currency: String,
    val category: ExpenseCategory,
    val status: ShoppingListStatus,
    val expenseId: String?,
    val notes: String?,
    val itemCount: Int,
    val purchasedCount: Int,
    val totalAmount: BigDecimal,
    val items: List<ShoppingListItem>,
    val createdAt: String,
    val updatedAt: String,
    val completedAt: String?,
) {
    val displayTitle: String
        get() = if (!title.isNullOrEmpty()) "${store.name} — $title" else store.name
}

data class CreateShoppingListInput(
    val storeId: String,
    val title: String? = null,
    val shoppingDate: String,
    val currency: String,
    val category: ExpenseCategory = ExpenseCategory.GROCERIES,
    val notes: String? = null,
    val items: List<CreateShoppingItemInput> = emptyList(),
)

data class UpdateShoppingListInput(
    val storeId: String,
    val title: String?,
    val shoppingDate: String,
    val currency: String,
    val category: ExpenseCategory,
    val notes: String?,
)

data class PriceObservation(
    val shoppingListId: String,
    val date: String,
    val unit: PricingUnit,
    val quantity: BigDecimal,
    val unitPrice: BigDecimal,
    val totalPrice: BigDecimal,
    val currency: String,
    val normalizedUnitPrice: BigDecimal,
) {
    val id: String get() = "$shoppingListId-$date-$unitPrice"
}

data class StorePriceSummary(
    val store: Store,
    val latestNormalizedPrice: BigDecimal,
    val minNormalizedPrice: BigDecimal,
    val avgNormalizedPrice: BigDecimal,
    val observationCount: Int,
    val lastPurchasedAt: String,
    val latestUnit: PricingUnit,
    val latestUnitPrice: BigDecimal,
    val latestCurrency: String,
    val observations: List<PriceObservation>,
) {
    val id: String get() = store.id
}

data class ProductPriceComparison(
    val product: Product,
    val currency: String,
    val normalizedUnit: String,
    val cheapestStoreId: String?,
    val stores: List<StorePriceSummary>,
    val missingRates: List<String>,
    val fx: FxInfo,
)

object ShoppingPricing {
    fun round(value: BigDecimal, scale: Int): BigDecimal =
        value.setScale(scale, RoundingMode.HALF_UP)

    fun totalPrice(quantity: BigDecimal, unitPrice: BigDecimal): BigDecimal =
        round(quantity.multiply(unitPrice), 2)

    fun unitPrice(quantity: BigDecimal, totalPrice: BigDecimal): BigDecimal? {
        if (quantity <= BigDecimal.ZERO) return null
        return totalPrice.divide(quantity, 4, RoundingMode.HALF_UP)
    }

    fun parseDecimal(raw: String): BigDecimal? {
        val cleaned = raw.trim().replace(",", ".")
        if (cleaned.isEmpty()) return null
        return runCatching { BigDecimal(cleaned) }.getOrNull()
    }

    fun formatQuantity(quantity: BigDecimal, unit: PricingUnit, locale: Locale = Locale.getDefault()): String {
        val df = DecimalFormat("#,##0.###", DecimalFormatSymbols.getInstance(locale)).apply {
            minimumFractionDigits = 0
            maximumFractionDigits = 3
        }
        return "${df.format(quantity)} ${unit.shortLabel}"
    }
}

// MARK: - Guest-Accessible Shared Shopping Lists

data class ShoppingListShareInfo(
    val shareToken: String,
    val shareUrl: String,
    val sharedAt: String,
)

data class SharedShoppingStore(
    val name: String,
    val address: String?,
    val latitude: Double?,
    val longitude: Double?,
)

data class SharedShoppingProduct(
    val name: String,
    val brand: String?,
    val presentation: String?,
    val defaultUnit: PricingUnit,
) {
    val subtitle: String?
        get() {
            val parts = listOfNotNull(
                brand?.trim()?.ifEmpty { null },
                presentation?.trim()?.ifEmpty { null },
            )
            return if (parts.isEmpty()) null else parts.joinToString(" · ")
        }
}

data class SharedShoppingItem(
    val id: String,
    val product: SharedShoppingProduct,
    val unit: PricingUnit,
    val quantity: BigDecimal,
    val unitPrice: BigDecimal?,
    val totalPrice: BigDecimal?,
    val purchased: Boolean,
    val notes: String?,
    val position: Int,
) {
    val effectiveTotal: BigDecimal?
        get() = totalPrice ?: unitPrice?.let { ShoppingPricing.totalPrice(quantity, it) }
}

data class SharedShoppingList(
    val shareToken: String,
    val title: String?,
    val store: SharedShoppingStore,
    val shoppingDate: String,
    val currency: String,
    val category: ExpenseCategory,
    val status: ShoppingListStatus,
    val notes: String?,
    val itemCount: Int,
    val purchasedCount: Int,
    val totalAmount: BigDecimal,
    val items: List<SharedShoppingItem>,
    val sharedAt: String?,
) {
    val displayTitle: String
        get() = if (!title.isNullOrEmpty()) "${store.name} — $title" else store.name
}

/**
 * Extracts a shared shopping list token from either an App Link
 * (`https://finance.wanaka.com.ar/shared/shopping/<token>`) or the custom
 * URL scheme (`wanaka://shared/shopping/<token>`).
 */
object SharedShoppingLinkParser {
    private val tokenRegex = Regex("^[A-Za-z0-9_-]{16,64}$")

    fun extractToken(rawUrl: String?): String? {
        if (rawUrl.isNullOrBlank()) return null
        val uri = runCatching { java.net.URI(rawUrl.trim()) }.getOrNull() ?: return null
        val scheme = uri.scheme?.lowercase() ?: return null
        val segments = (uri.path ?: "").split('/').filter { it.isNotEmpty() }

        val candidate = when (scheme) {
            "wanaka" -> when {
                uri.host?.lowercase() == "shared" && segments.size == 2 && segments[0] == "shopping" -> segments[1]
                segments.size == 3 && segments[0] == "shared" && segments[1] == "shopping" -> segments[2]
                else -> null
            }
            "https", "http" -> when {
                segments.size == 3 && segments[0] == "shared" && segments[1] == "shopping" -> segments[2]
                else -> null
            }
            else -> null
        }

        return candidate?.takeIf { tokenRegex.matches(it) }
    }
}
