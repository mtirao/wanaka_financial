package com.mtirao.personalfinancial.core.network

import okhttp3.Interceptor
import okhttp3.Response

/**
 * Turns every non-2xx HTTP response into an [ApiErrorIOException] parsed from the backend's
 * JSON error envelope (`{ errorCode, errorMessage, errorDetails }`), mirroring iOS
 * `ErrorEnvelopeMiddleware`.
 */
class ErrorEnvelopeInterceptor : Interceptor {
    override fun intercept(chain: Interceptor.Chain): Response {
        val response = chain.proceed(chain.request())
        if (response.isSuccessful) return response

        val bodyText = runCatching {
            response.peekBody(1L shl 20).string()
        }.getOrNull()
        val apiError = ApiError.fromResponse(
            status = response.code,
            body = bodyText,
            fallbackMessage = response.message.ifBlank { "HTTP ${response.code}" },
        )
        response.close()
        throw ApiErrorIOException(apiError)
    }
}
