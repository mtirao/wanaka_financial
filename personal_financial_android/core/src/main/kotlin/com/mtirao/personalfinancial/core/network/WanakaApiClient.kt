package com.mtirao.personalfinancial.core.network

import com.mtirao.personalfinancial.api.apis.DefaultApi
import com.mtirao.personalfinancial.api.infrastructure.Serializer
import com.mtirao.personalfinancial.api.models.EquitySignal
import com.mtirao.personalfinancial.api.models.ExperienceLevel
import com.mtirao.personalfinancial.api.models.HoldingKind
import com.mtirao.personalfinancial.api.models.MarketDropReaction
import com.mtirao.personalfinancial.api.models.PricingUnit
import com.mtirao.personalfinancial.api.models.RiskTier
import com.mtirao.personalfinancial.api.models.ShoppingListStatus
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.modules.SerializersModule
import kotlinx.serialization.modules.contextual
import okhttp3.CookieJar
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import retrofit2.Response
import retrofit2.Retrofit
import retrofit2.converter.kotlinx.serialization.asConverterFactory
import retrofit2.converter.scalars.ScalarsConverterFactory
import java.io.IOException
import java.util.concurrent.TimeUnit

/**
 * Connection to `personal_financial_backend`.
 *
 * Wraps the OpenAPI-generated Retrofit [DefaultApi] with:
 * - Cookie-session auth via the supplied [CookieJar] (never exposes tokens in app code)
 * - 30-second timeouts (gives upstream Yahoo Finance + AI equity analysis room to complete)
 * - [ErrorEnvelopeInterceptor] turning every non-2xx into a normalized [ApiError]
 * - Explicit `null` JSON encoding so `PUT` updates clear optional fields like `description`/`notes`.
 */
class WanakaApiClient(
    baseUrl: String,
    cookieJar: CookieJar = CookieJar.NO_COOKIES,
    httpClientBuilder: (OkHttpClient.Builder) -> OkHttpClient.Builder = { it },
) {
    val baseUrl: String = baseUrl.trimEnd('/') + "/"

    val okHttpClient: OkHttpClient = httpClientBuilder(
        OkHttpClient.Builder()
            .cookieJar(cookieJar)
            .connectTimeout(30, TimeUnit.SECONDS)
            .readTimeout(135, TimeUnit.SECONDS)
            .writeTimeout(30, TimeUnit.SECONDS)
            .addInterceptor(ErrorEnvelopeInterceptor())
    ).build()

    @OptIn(ExperimentalSerializationApi::class)
    val json: Json = Json {
        serializersModule = SerializersModule {
            include(Serializer.kotlinxSerializationAdapters)
            contextual(EquitySignal.serializer())
            contextual(ExperienceLevel.serializer())
            contextual(HoldingKind.serializer())
            contextual(MarketDropReaction.serializer())
            contextual(PricingUnit.serializer())
            contextual(RiskTier.serializer())
            contextual(ShoppingListStatus.serializer())
        }
        ignoreUnknownKeys = true
        encodeDefaults = true
        explicitNulls = true
        isLenient = true
    }

    val api: DefaultApi = Retrofit.Builder()
        .baseUrl(this.baseUrl)
        .client(okHttpClient)
        .addConverterFactory(ScalarsConverterFactory.create())
        .addConverterFactory(json.asConverterFactory("application/json".toMediaType()))
        .build()
        .create(DefaultApi::class.java)

    /** Runs a generated-client call returning a JSON body; normalizes all failures to [ApiError]. */
    suspend fun <T> call(operation: suspend (DefaultApi) -> Response<T>): T {
        val response = executeRaw(operation)
        return response.body() ?: throw ApiError.DECODING
    }

    /** Runs a generated-client call returning the raw Retrofit [Response] (headers + body). */
    suspend fun <T> callResponse(operation: suspend (DefaultApi) -> Response<T>): Response<T> =
        executeRaw(operation)

    /** Runs a generated-client call expecting an empty body (204 No Content / 200 Unit). */
    suspend fun callNoContent(operation: suspend (DefaultApi) -> Response<Unit>) {
        executeRaw(operation)
    }

    /** Executes a direct JSON HTTP request relative to [baseUrl] with normalized [ApiError] handling. */
    suspend fun rawRequest(
        method: String,
        path: String,
        jsonBody: String? = null,
    ): String = withContext(Dispatchers.IO) {
        val url = baseUrl + path.trimStart('/')
        val body = when {
            jsonBody != null -> jsonBody.toRequestBody("application/json".toMediaType())
            method.equals("POST", ignoreCase = true) || method.equals("PUT", ignoreCase = true) || method.equals("PATCH", ignoreCase = true) ->
                "".toRequestBody("application/json".toMediaType())
            else -> null
        }
        val request = Request.Builder()
            .url(url)
            .header("Accept", "application/json")
            .method(method, body)
            .build()
        try {
            okHttpClient.newCall(request).execute().use { resp ->
                val text = resp.body?.string().orEmpty()
                if (!resp.isSuccessful) {
                    throw ApiError.fromResponse(
                        status = resp.code,
                        body = text,
                        fallbackMessage = resp.message,
                    )
                }
                text
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: ApiError) {
            throw e
        } catch (e: ApiErrorIOException) {
            throw e.apiError
        } catch (_: IOException) {
            throw ApiError.NETWORK
        }
    }

    private suspend fun <T> executeRaw(operation: suspend (DefaultApi) -> Response<T>): Response<T> {
        return try {
            val response = operation(api)
            if (!response.isSuccessful) {
                val errBody = runCatching { response.errorBody()?.string() }.getOrNull()
                throw ApiError.fromResponse(
                    status = response.code(),
                    body = errBody,
                    fallbackMessage = response.message(),
                )
            }
            response
        } catch (e: CancellationException) {
            throw e
        } catch (e: ApiError) {
            throw e
        } catch (e: ApiErrorIOException) {
            throw e.apiError
        } catch (_: SerializationException) {
            throw ApiError.DECODING
        } catch (_: IOException) {
            throw ApiError.NETWORK
        } catch (_: IllegalArgumentException) {
            throw ApiError.DECODING
        }
    }
}
