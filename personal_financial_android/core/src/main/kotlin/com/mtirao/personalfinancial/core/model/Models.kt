package com.mtirao.personalfinancial.core.model

import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.descriptors.PrimitiveKind
import kotlinx.serialization.descriptors.PrimitiveSerialDescriptor
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.JsonDecoder
import kotlinx.serialization.json.JsonEncoder
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.JsonUnquotedLiteral
import java.math.BigDecimal
import java.math.MathContext
import java.math.RoundingMode

/**
 * Serializes [BigDecimal] as an exact JSON number (and reads both JSON numbers and strings)
 * so persisted outbox records and domain models never lose decimal precision.
 */
object BigDecimalSerializer : KSerializer<BigDecimal> {
    override val descriptor: SerialDescriptor =
        PrimitiveSerialDescriptor("BigDecimal", PrimitiveKind.STRING)

    @OptIn(kotlinx.serialization.ExperimentalSerializationApi::class)
    override fun serialize(encoder: Encoder, value: BigDecimal) {
        val plain = value.stripTrailingZeros().toPlainString()
        if (encoder is JsonEncoder) {
            encoder.encodeJsonElement(JsonUnquotedLiteral(plain))
        } else {
            encoder.encodeString(plain)
        }
    }

    override fun deserialize(decoder: Decoder): BigDecimal {
        if (decoder is JsonDecoder) {
            val element = decoder.decodeJsonElement()
            if (element is JsonPrimitive) {
                return BigDecimal(element.content)
            }
        }
        return BigDecimal(decoder.decodeString())
    }
}

/** Rounds to [scale] decimal places using half-up rounding to match Postgres `numeric(20, 2)`. */
fun BigDecimal.roundedToCurrency(scale: Int = 2): BigDecimal =
    setScale(scale, RoundingMode.HALF_UP)

/** Exact `Double` -> `BigDecimal` conversion via shortest round-trip string representation. */
fun Double.toApiDecimal(): BigDecimal = BigDecimal(this.toString())

/** Numeric equality helper for [BigDecimal] (ignores scale differences like 10.0 vs 10.00). */
fun BigDecimal.numericEquals(other: BigDecimal): Boolean = compareTo(other) == 0

/** The signed-in user as the app knows it (mapped from the backend's `{ id, username, emailVerified }`). */
@Serializable
data class User(
    val id: String,
    val email: String,
    val name: String,
    val emailVerified: Boolean = true,
)

@Serializable
enum class RegistrationMode {
    INVITE,
    OPEN,
    CLOSED,
}

@Serializable
data class AuthConfig(
    val registrationMode: RegistrationMode,
    val emailVerificationRequired: Boolean,
)

data class RegisterInput(
    val email: String,
    val password: String,
    val inviteCode: String? = null,
    val rememberMe: Boolean = true,
)

data class RegisterResult(
    val user: User,
    val emailVerificationRequired: Boolean,
    val signedIn: Boolean,
)

data class AccountExportPayload(
    val json: String,
    val filename: String,
)

@Serializable
data class LoginCredentials(
    val username: String,
    val password: String,
    val rememberMe: Boolean,
)

/** The user's profile — every field served by `/profile` (empty strings = not set). */
@Serializable
data class Profile(
    val firstname: String = "",
    val lastname: String = "",
    val email: String = "",
    val cellphone: String = "",
    val phone: String = "",
    val gender: String = "",
    val address: String = "",
    val city: String = "",
) {
    val fullName: String
        get() = listOf(firstname, lastname).filter { it.isNotEmpty() }.joinToString(" ")

    companion object {
        fun displayName(profile: Profile?, fallback: String): String {
            val full = profile?.fullName?.trim().orEmpty()
            return full.ifEmpty { fallback }
        }

        fun initials(name: String): String =
            name.trim()
                .split(Regex("\\s+"))
                .filter { it.isNotEmpty() }
                .take(2)
                .mapNotNull { it.firstOrNull()?.uppercaseChar() }
                .joinToString("")
    }
}

class FieldValidationErrors(
    val fields: Map<out Any, String>,
) : Exception(fields.entries.sortedBy { it.key.toString() }.joinToString("; ") { "${it.key}: ${it.value}" }) {
    @Suppress("UNCHECKED_CAST")
    fun <F : Any> typedFields(): Map<F, String> = fields as Map<F, String>
}

@Serializable
data class Expense(
    val id: String,
    /** Calendar day the money was spent, `YYYY-MM-DD` (local, no time zone). */
    val date: String,
    /** Optional local 24-hour time (`HH:MM`) used for behavioral nudge analysis. */
    val spentTime: String? = null,
    @Serializable(with = BigDecimalSerializer::class)
    val amount: BigDecimal,
    val currency: String,
    val category: ExpenseCategory,
    val description: String? = null,
    /** Present when this expense was created by completing a shopping list. */
    val shoppingListId: String? = null,
    val createdAt: String,
    val updatedAt: String,
)

/** Body for creating or updating (PUT replacing every field) an expense. */
@Serializable
data class ExpenseInput(
    val date: String,
    val spentTime: String? = null,
    @Serializable(with = BigDecimalSerializer::class)
    val amount: BigDecimal,
    val currency: String,
    val category: ExpenseCategory,
    val description: String? = null,
)

@Serializable
enum class EquityAiProvider(
    val wire: String,
    val label: String,
    val shortLabel: String,
    val detail: String,
    val defaultModel: String,
    val availableModels: List<String>,
) {
    ANTHROPIC(
        wire = "anthropic",
        label = "Anthropic (Claude)",
        shortLabel = "Anthropic",
        detail = "Fast single-turn narrative via Anthropic Messages API.",
        defaultModel = "claude-sonnet-5-5",
        availableModels = listOf("claude-sonnet-5-5", "claude-opus-4-6", "claude-haiku-4-5"),
    ),
    GEMINI(
        wire = "gemini",
        label = "Google Gemini API",
        shortLabel = "Gemini API",
        detail = "Fast direct HTTP narrative via Gemini Interactions API (v1).",
        defaultModel = "gemini-4-hydrogen",
        availableModels = listOf(
            "gemini-4-hydrogen",
            "gemini-helium",
            "gemini-4-neon",
            "gemini-4-carbon",
            "gemini-3.5-flash-lite",
        ),
    ),
    ANTIGRAVITY(
        wire = "antigravity",
        label = "Antigravity Agent",
        shortLabel = "Antigravity Agent",
        detail = "Managed agent in a remote sandbox with web access.",
        defaultModel = "gemini-4-hydrogen",
        availableModels = listOf("gemini-4-hydrogen", "gemini-4-neon", "gemini-4-carbon"),
    );

    companion object {
        fun fromWire(raw: String?): EquityAiProvider {
            val normalized = raw?.trim()?.lowercase() ?: return ANTHROPIC
            return entries.firstOrNull { it.wire == normalized } ?: ANTHROPIC
        }
    }
}

@Serializable
data class Preferences(
    val baseCurrency: String,
    val equityAiProvider: EquityAiProvider = EquityAiProvider.ANTHROPIC,
    val equityAiModel: String? = null,
) {
    val effectiveAiModel: String
        get() = equityAiModel?.trim()?.takeIf { it.isNotEmpty() } ?: equityAiProvider.defaultModel

    companion object {
        val DEFAULT = Preferences(baseCurrency = "USD")
    }
}

/** `rates[X]` = units of X per 1 `base`. */
@Serializable
data class FxRates(
    val base: String,
    val asOf: String,
    val source: String,
    val rates: Map<String, Double>,
) {
    /** `amount` in `currency` converted to `base`; null when there's no rate. */
    fun convert(amount: BigDecimal, fromCurrency: String): BigDecimal? {
        if (fromCurrency == base) return amount
        val rate = rates[fromCurrency] ?: return null
        if (rate <= 0.0) return null
        return amount.divide(BigDecimal.valueOf(rate), MathContext.DECIMAL128)
    }
}

/** Same currency list as the React and iOS apps. */
val SUPPORTED_CURRENCIES: List<String> = listOf(
    "USD", "EUR", "GBP", "ARS", "BRL", "MXN", "CAD", "AUD", "CHF", "JPY",
)
