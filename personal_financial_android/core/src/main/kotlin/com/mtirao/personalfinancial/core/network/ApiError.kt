package com.mtirao.personalfinancial.core.network

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.io.IOException

/**
 * Normalized backend error matching React `ApiError` and iOS `APIError`.
 *
 * Every backend error is `{ errorCode, errorMessage, errorDetails }`, where 422
 * `VALIDATION_FAILED` carries `errorDetails.fields = { field: message }`.
 * (`{ error, message }` is also parsed for proxies and older servers.)
 */
data class ApiError(
    /** HTTP status; `null` when the server couldn't be reached. */
    val status: Int?,
    val code: String? = null,
    override val message: String,
    val fields: Map<String, String> = emptyMap(),
) : Exception(message) {

    val errorDescription: String
        get() {
            if (fields.isEmpty()) return message
            val details = fields.entries
                .sortedBy { it.key }
                .joinToString("; ") { "${it.key}: ${it.value}" }
            return "$message $details"
        }

    val isUnauthorized: Boolean
        get() = status == 401

    /** The server couldn't be reached (offline, DNS, refused, timed out). */
    val isNetworkFailure: Boolean
        get() = status == null && code != "DECODING_FAILED"

    /**
     * Recording information was refused because the investor profile is missing or
     * more than a year old (`403 INVESTOR_PROFILE_REQUIRED` / `INVESTOR_PROFILE_EXPIRED`).
     */
    val isInvestorProfileRequired: Boolean
        get() = status == 403 && (code == "INVESTOR_PROFILE_REQUIRED" || code == "INVESTOR_PROFILE_EXPIRED")

    companion object {
        val NETWORK = ApiError(
            status = null,
            message = "Can't reach the server. Check your connection and try again.",
        )

        val DECODING = ApiError(
            status = null,
            code = "DECODING_FAILED",
            message = "The server sent an unexpected response.",
        )

        private val envelopeJson = Json { ignoreUnknownKeys = true }

        @Serializable
        private data class ErrorDetailsEnvelope(
            val fields: Map<String, String>? = null,
        )

        @Serializable
        private data class ErrorEnvelope(
            val message: String? = null,
            val error: String? = null,
            val errorMessage: String? = null,
            val errorCode: String? = null,
            val errorDetails: ErrorDetailsEnvelope? = null,
        )

        fun fromResponse(status: Int, body: String?, fallbackMessage: String = "HTTP $status"): ApiError {
            val envelope = body?.takeIf { it.isNotBlank() }?.let {
                runCatching { envelopeJson.decodeFromString<ErrorEnvelope>(it) }.getOrNull()
            }
            val msg = envelope?.message
                ?: envelope?.errorMessage
                ?: fallbackMessage.ifBlank { "HTTP $status" }
            return ApiError(
                status = status,
                code = envelope?.errorCode ?: envelope?.error,
                message = msg,
                fields = envelope?.errorDetails?.fields ?: emptyMap(),
            )
        }
    }
}

/**
 * Thrown inside OkHttp interceptor so every non-2xx HTTP response surfaces its parsed [ApiError],
 * even when the OpenAPI spec doesn't document an error body for that status code.
 */
class ApiErrorIOException(val apiError: ApiError) : IOException(apiError.errorDescription)
