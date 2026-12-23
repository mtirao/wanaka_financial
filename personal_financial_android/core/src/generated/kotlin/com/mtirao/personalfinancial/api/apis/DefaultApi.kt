package com.mtirao.personalfinancial.api.apis

import com.mtirao.personalfinancial.api.infrastructure.CollectionFormats.*
import retrofit2.http.*
import retrofit2.Response
import okhttp3.RequestBody
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

import com.mtirao.personalfinancial.api.models.AccountExportDTO
import com.mtirao.personalfinancial.api.models.ApiError
import com.mtirao.personalfinancial.api.models.AssessmentRequest
import com.mtirao.personalfinancial.api.models.AssetDTO
import com.mtirao.personalfinancial.api.models.AuthConfigDTO
import com.mtirao.personalfinancial.api.models.ChangePasswordRequest
import com.mtirao.personalfinancial.api.models.CreateAssetRequest
import com.mtirao.personalfinancial.api.models.CreateShoppingItemRequest
import com.mtirao.personalfinancial.api.models.CreateShoppingListRequest
import com.mtirao.personalfinancial.api.models.DeleteConfirmationRequest
import com.mtirao.personalfinancial.api.models.DeleteConfirmationResponse
import com.mtirao.personalfinancial.api.models.EquityInsightDTO
import com.mtirao.personalfinancial.api.models.ExpenseDTO
import com.mtirao.personalfinancial.api.models.ExpenseRequest
import com.mtirao.personalfinancial.api.models.ForgotPasswordRequest
import com.mtirao.personalfinancial.api.models.FxRates
import com.mtirao.personalfinancial.api.models.Health
import com.mtirao.personalfinancial.api.models.InvestorProfileDTO
import com.mtirao.personalfinancial.api.models.LoginRequest
import com.mtirao.personalfinancial.api.models.LogoutResponse
import com.mtirao.personalfinancial.api.models.NetWorthSummary
import com.mtirao.personalfinancial.api.models.NudgeDashboardDTO
import com.mtirao.personalfinancial.api.models.NudgeGoalDTO
import com.mtirao.personalfinancial.api.models.NudgeLogDTO
import com.mtirao.personalfinancial.api.models.NudgePredictionDTO
import com.mtirao.personalfinancial.api.models.PatchAssetRequest
import com.mtirao.personalfinancial.api.models.PatchExpenseRequest
import com.mtirao.personalfinancial.api.models.PatchPreferencesRequest
import com.mtirao.personalfinancial.api.models.PatchProductRequest
import com.mtirao.personalfinancial.api.models.PatchShoppingItemRequest
import com.mtirao.personalfinancial.api.models.PatchShoppingListRequest
import com.mtirao.personalfinancial.api.models.PatchStoreRequest
import com.mtirao.personalfinancial.api.models.PatchValuationRequest
import com.mtirao.personalfinancial.api.models.Preferences
import com.mtirao.personalfinancial.api.models.ProductDTO
import com.mtirao.personalfinancial.api.models.ProductPriceComparisonDTO
import com.mtirao.personalfinancial.api.models.ProductRequest
import com.mtirao.personalfinancial.api.models.ProfileDTO
import com.mtirao.personalfinancial.api.models.RegisterRequest
import com.mtirao.personalfinancial.api.models.RegisterResponse
import com.mtirao.personalfinancial.api.models.ResetPasswordRequest
import com.mtirao.personalfinancial.api.models.ResolveNudgeRequest
import com.mtirao.personalfinancial.api.models.ShoppingListDetailDTO
import com.mtirao.personalfinancial.api.models.ShoppingListItemDTO
import com.mtirao.personalfinancial.api.models.ShoppingListSummaryDTO
import com.mtirao.personalfinancial.api.models.StoreDTO
import com.mtirao.personalfinancial.api.models.StoreRequest
import com.mtirao.personalfinancial.api.models.UpdateAssetRequest
import com.mtirao.personalfinancial.api.models.UpdateShoppingItemRequest
import com.mtirao.personalfinancial.api.models.UpdateShoppingListRequest
import com.mtirao.personalfinancial.api.models.UpsertNudgeGoalRequest
import com.mtirao.personalfinancial.api.models.UserResponse
import com.mtirao.personalfinancial.api.models.ValuationDTO
import com.mtirao.personalfinancial.api.models.ValuationRequest
import com.mtirao.personalfinancial.api.models.VerifyEmailRequest

interface DefaultApi {
    /**
     * Analyze all tickers from the signed-in user&#39;s equity holdings (optional ?ai&#x3D;true)
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `ai`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param ai  (optional)
     * @return [kotlin.collections.List<EquityInsightDTO>]
     */
    @GET("equities/analyze/batch/default")
    suspend fun analyzeDefaultEquities(@Query("ai") ai: kotlin.Boolean? = null): Response<kotlin.collections.List<EquityInsightDTO>>

    /**
     * Analyze a single equity ticker with technical indicators and BUY/HOLD/SELL signal (optional ?ai&#x3D;true)
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `ai`
     *  - 404: `ticker` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param ticker 
     * @param ai  (optional)
     * @return [EquityInsightDTO]
     */
    @GET("equities/analyze/{ticker}")
    suspend fun analyzeEquity(@Path("ticker") ticker: kotlin.String, @Query("ai") ai: kotlin.Boolean? = null): Response<EquityInsightDTO>

    /**
     * Run predictive spending-window analysis over recent expenses and log a new nudge
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `lookbackDays` or `tzOffsetMinutes`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param tzOffsetMinutes  (optional)
     * @param lookbackDays  (optional)
     * @return [NudgePredictionDTO]
     */
    @POST("nudges/analyze")
    suspend fun analyzeNudges(@Query("tzOffsetMinutes") tzOffsetMinutes: kotlin.Int? = null, @Query("lookbackDays") lookbackDays: kotlin.Int? = null): Response<NudgePredictionDTO>

    /**
     * Score a risk assessment and create or replace the investor profile
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param assessmentRequest  (optional)
     * @return [InvestorProfileDTO]
     */
    @PUT("investor-profile")
    suspend fun assessInvestorProfile(@Body assessmentRequest: AssessmentRequest? = null): Response<InvestorProfileDTO>

    /**
     * Public auth capabilities (registration mode and email verification requirement)
     * 
     * Responses:
     *  - 200: 
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @return [AuthConfigDTO]
     */
    @GET("auth/config")
    suspend fun authConfig(): Response<AuthConfigDTO>

    /**
     * Change the signed-in user&#39;s password and revoke all active sessions
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param changePasswordRequest  (optional)
     * @return [LogoutResponse]
     */
    @POST("auth/change-password")
    suspend fun changePassword(@Body changePasswordRequest: ChangePasswordRequest? = null): Response<LogoutResponse>

    /**
     * Complete a shopping list and create or update its linked expense (403 without a current investor profile)
     * 
     * Responses:
     *  - 200: 
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @return [ShoppingListDetailDTO]
     */
    @POST("shopping-lists/{id}/complete")
    suspend fun completeShoppingList(@Path("id") id: kotlin.String): Response<ShoppingListDetailDTO>

    /**
     * Create an asset or debt with its first valuation (403 without a current investor profile)
     * 
     * Responses:
     *  - 201: 
     *  - 400: Invalid `body`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param createAssetRequest  (optional)
     * @return [AssetDTO]
     */
    @POST("assets")
    suspend fun createAsset(@Body createAssetRequest: CreateAssetRequest? = null): Response<AssetDTO>

    /**
     * Record an expense (403 without a current investor profile)
     * 
     * Responses:
     *  - 201: 
     *  - 400: Invalid `body`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param expenseRequest  (optional)
     * @return [ExpenseDTO]
     */
    @POST("expenses")
    suspend fun createExpense(@Body expenseRequest: ExpenseRequest? = null): Response<ExpenseDTO>

    /**
     * Add a product to the catalog (403 without a current investor profile)
     * 
     * Responses:
     *  - 201: 
     *  - 400: Invalid `body`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param productRequest  (optional)
     * @return [ProductDTO]
     */
    @POST("products")
    suspend fun createProduct(@Body productRequest: ProductRequest? = null): Response<ProductDTO>

    /**
     * Create the profile
     * 
     * Responses:
     *  - 204: 
     *  - 400: Invalid `body`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param profileDTO  (optional)
     * @return [Unit]
     */
    @POST("profile")
    suspend fun createProfile(@Body profileDTO: ProfileDTO? = null): Response<Unit>

    /**
     * Add a product item to a shopping list (403 without a current investor profile)
     * 
     * Responses:
     *  - 201: 
     *  - 400: Invalid `body`
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @param createShoppingItemRequest  (optional)
     * @return [ShoppingListItemDTO]
     */
    @POST("shopping-lists/{id}/items")
    suspend fun createShoppingItem(@Path("id") id: kotlin.String, @Body createShoppingItemRequest: CreateShoppingItemRequest? = null): Response<ShoppingListItemDTO>

    /**
     * Create a shopping list for a store (403 without a current investor profile)
     * 
     * Responses:
     *  - 201: 
     *  - 400: Invalid `body`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param createShoppingListRequest  (optional)
     * @return [ShoppingListDetailDTO]
     */
    @POST("shopping-lists")
    suspend fun createShoppingList(@Body createShoppingListRequest: CreateShoppingListRequest? = null): Response<ShoppingListDetailDTO>

    /**
     * Save a store with address and optional map coordinates (403 without a current investor profile)
     * 
     * Responses:
     *  - 201: 
     *  - 400: Invalid `body`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param storeRequest  (optional)
     * @return [StoreDTO]
     */
    @POST("stores")
    suspend fun createStore(@Body storeRequest: StoreRequest? = null): Response<StoreDTO>

    /**
     * Record a new valuation entry (403 without a current investor profile)
     * 
     * Responses:
     *  - 201: 
     *  - 400: Invalid `body`
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @param valuationRequest  (optional)
     * @return [ValuationDTO]
     */
    @POST("assets/{id}/valuations")
    suspend fun createValuation(@Path("id") id: kotlin.String, @Body valuationRequest: ValuationRequest? = null): Response<ValuationDTO>

    /**
     * Permanently delete the signed-in user&#39;s account and all associated data (requires X-Delete-Confirmation header)
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `X-Delete-Confirmation`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param xDeleteConfirmation  (optional)
     * @return [LogoutResponse]
     */
    @DELETE("account")
    suspend fun deleteAccount(@Header("X-Delete-Confirmation") xDeleteConfirmation: kotlin.String? = null): Response<LogoutResponse>

    /**
     * Delete an asset or debt and its valuations
     * 
     * Responses:
     *  - 204: 
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @return [Unit]
     */
    @DELETE("assets/{id}")
    suspend fun deleteAsset(@Path("id") id: kotlin.String): Response<Unit>

    /**
     * Delete an expense
     * 
     * Responses:
     *  - 204: 
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @return [Unit]
     */
    @DELETE("expenses/{id}")
    suspend fun deleteExpense(@Path("id") id: kotlin.String): Response<Unit>

    /**
     * Delete a product (409 if referenced by shopping lists)
     * 
     * Responses:
     *  - 204: 
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @return [Unit]
     */
    @DELETE("products/{id}")
    suspend fun deleteProduct(@Path("id") id: kotlin.String): Response<Unit>

    /**
     * Remove an item from a shopping list
     * 
     * Responses:
     *  - 204: 
     *  - 404: `id` or `itemId` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @param itemId 
     * @return [Unit]
     */
    @DELETE("shopping-lists/{id}/items/{itemId}")
    suspend fun deleteShoppingItem(@Path("id") id: kotlin.String, @Path("itemId") itemId: kotlin.String): Response<Unit>

    /**
     * Delete a shopping list (optional ?deleteExpense&#x3D;true)
     * 
     * Responses:
     *  - 204: 
     *  - 400: Invalid `deleteExpense`
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @param deleteExpense  (optional)
     * @return [Unit]
     */
    @DELETE("shopping-lists/{id}")
    suspend fun deleteShoppingList(@Path("id") id: kotlin.String, @Query("deleteExpense") deleteExpense: kotlin.Boolean? = null): Response<Unit>

    /**
     * Delete a store (409 if referenced by shopping lists)
     * 
     * Responses:
     *  - 204: 
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @return [Unit]
     */
    @DELETE("stores/{id}")
    suspend fun deleteStore(@Path("id") id: kotlin.String): Response<Unit>

    /**
     * Delete a valuation (not the last one)
     * 
     * Responses:
     *  - 204: 
     *  - 404: `id` or `valuationId` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @param valuationId 
     * @return [Unit]
     */
    @DELETE("assets/{id}/valuations/{valuationId}")
    suspend fun deleteValuation(@Path("id") id: kotlin.String, @Path("valuationId") valuationId: kotlin.String): Response<Unit>

    /**
     * Duplicate a shopping list and its items into a new open list
     * 
     * Responses:
     *  - 404: `id` not found
     *  - 201: 
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @return [ShoppingListDetailDTO]
     */
    @POST("shopping-lists/{id}/duplicate")
    suspend fun duplicateShoppingList(@Path("id") id: kotlin.String): Response<ShoppingListDetailDTO>

    /**
     * Export all data owned by the signed-in user as a portable JSON archive
     * 
     * Responses:
     *  - 200: 
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @return [AccountExportDTO]
     */
    @GET("account/export")
    suspend fun exportAccount(): Response<AccountExportDTO>

    /**
     * Request a single-use password reset email (always returns ok)
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param forgotPasswordRequest  (optional)
     * @return [LogoutResponse]
     */
    @POST("auth/forgot-password")
    suspend fun forgotPassword(@Body forgotPasswordRequest: ForgotPasswordRequest? = null): Response<LogoutResponse>

    /**
     * Get one asset or debt
     * 
     * Responses:
     *  - 200: 
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @return [AssetDTO]
     */
    @GET("assets/{id}")
    suspend fun getAsset(@Path("id") id: kotlin.String): Response<AssetDTO>

    /**
     * Get one expense
     * 
     * Responses:
     *  - 200: 
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @return [ExpenseDTO]
     */
    @GET("expenses/{id}")
    suspend fun getExpense(@Path("id") id: kotlin.String): Response<ExpenseDTO>

    /**
     * Live exchange rates re-based to ?base&#x3D; (default USD), cached with offline fallback
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `base`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param base  (optional)
     * @return [FxRates]
     */
    @GET("fx/rates")
    suspend fun getFxRates(@Query("base") base: kotlin.String? = null): Response<FxRates>

    /**
     * The user&#39;s investor profile (404 until the first assessment); reviewDueAt &#x3D; a year after the last one
     * 
     * Responses:
     *  - 200: 
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @return [InvestorProfileDTO]
     */
    @GET("investor-profile")
    suspend fun getInvestorProfile(): Response<InvestorProfileDTO>

    /**
     * Net-worth summary in ?currency&#x3D; (default USD)
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `currency`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param currency  (optional)
     * @return [NetWorthSummary]
     */
    @GET("net-worth")
    suspend fun getNetWorth(@Query("currency") currency: kotlin.String? = null): Response<NetWorthSummary>

    /**
     * Behavioral nudges dashboard (North Star goal, stats, and recent nudges)
     * 
     * Responses:
     *  - 200: 
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @return [NudgeDashboardDTO]
     */
    @GET("nudges")
    suspend fun getNudgeDashboard(): Response<NudgeDashboardDTO>

    /**
     * The user&#39;s preferences (defaults until saved)
     * 
     * Responses:
     *  - 200: 
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @return [Preferences]
     */
    @GET("preferences")
    suspend fun getPreferences(): Response<Preferences>

    /**
     * Get one product
     * 
     * Responses:
     *  - 200: 
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @return [ProductDTO]
     */
    @GET("products/{id}")
    suspend fun getProduct(@Path("id") id: kotlin.String): Response<ProductDTO>

    /**
     * Compare historical prices for a product across stores (cheapest first)
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `currency`
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @param currency  (optional)
     * @return [ProductPriceComparisonDTO]
     */
    @GET("products/{id}/prices")
    suspend fun getProductPrices(@Path("id") id: kotlin.String, @Query("currency") currency: kotlin.String? = null): Response<ProductPriceComparisonDTO>

    /**
     * The signed-in user&#39;s profile (404 until created)
     * 
     * Responses:
     *  - 200: 
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @return [ProfileDTO]
     */
    @GET("profile")
    suspend fun getProfile(): Response<ProfileDTO>

    /**
     * Get a shopping list with its store and ordered items
     * 
     * Responses:
     *  - 200: 
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @return [ShoppingListDetailDTO]
     */
    @GET("shopping-lists/{id}")
    suspend fun getShoppingList(@Path("id") id: kotlin.String): Response<ShoppingListDetailDTO>

    /**
     * Get one store
     * 
     * Responses:
     *  - 200: 
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @return [StoreDTO]
     */
    @GET("stores/{id}")
    suspend fun getStore(@Path("id") id: kotlin.String): Response<StoreDTO>

    /**
     * Get one valuation
     * 
     * Responses:
     *  - 200: 
     *  - 404: `id` or `valuationId` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @param valuationId 
     * @return [ValuationDTO]
     */
    @GET("assets/{id}/valuations/{valuationId}")
    suspend fun getValuation(@Path("id") id: kotlin.String, @Path("valuationId") valuationId: kotlin.String): Response<ValuationDTO>

    /**
     * Liveness check
     * 
     * Responses:
     *  - 200: 
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @return [Health]
     */
    @GET("health")
    suspend fun health(): Response<Health>

    /**
     * Every valuation of every item the user owns, newest first
     * 
     * Responses:
     *  - 200: 
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @return [kotlin.collections.List<ValuationDTO>]
     */
    @GET("valuations")
    suspend fun listAllValuations(): Response<kotlin.collections.List<ValuationDTO>>


    /**
    * enum for parameter kind
    */
    enum class KindListAssets(val value: kotlin.String) {
        @SerialName(value = "asset") asset("asset"),
        @SerialName(value = "liability") liability("liability")
    }

    /**
     * List the user&#39;s assets and debts (optionally ?kind&#x3D;asset|liability)
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `kind`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param kind  (optional)
     * @return [kotlin.collections.List<AssetDTO>]
     */
    @GET("assets")
    suspend fun listAssets(@Query("kind") kind: KindListAssets? = null): Response<kotlin.collections.List<AssetDTO>>

    /**
     * List the user&#39;s expenses, newest first (optional ?from&#x3D;&amp;to&#x3D;)
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `to` or `from`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param from  (optional)
     * @param to  (optional)
     * @return [kotlin.collections.List<ExpenseDTO>]
     */
    @GET("expenses")
    suspend fun listExpenses(@Query("from") from: kotlin.String? = null, @Query("to") to: kotlin.String? = null): Response<kotlin.collections.List<ExpenseDTO>>

    /**
     * List logged behavioral nudges, newest first
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `limit`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param limit  (optional)
     * @return [kotlin.collections.List<NudgeLogDTO>]
     */
    @GET("nudges/history")
    suspend fun listNudgeHistory(@Query("limit") limit: kotlin.Int? = null): Response<kotlin.collections.List<NudgeLogDTO>>

    /**
     * List or search (?q&#x3D;) the user&#39;s product catalog
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `q`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param q  (optional)
     * @return [kotlin.collections.List<ProductDTO>]
     */
    @GET("products")
    suspend fun listProducts(@Query("q") q: kotlin.String? = null): Response<kotlin.collections.List<ProductDTO>>


    /**
    * enum for parameter status
    */
    enum class StatusListShoppingLists(val value: kotlin.String) {
        @SerialName(value = "open") `open`("open"),
        @SerialName(value = "completed") completed("completed")
    }

    /**
     * List shopping lists (optional ?status&#x3D;, ?storeId&#x3D;, ?from&#x3D;, ?to&#x3D;)
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `to` or `from` or `storeId` or `status`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param status  (optional)
     * @param storeId  (optional)
     * @param from  (optional)
     * @param to  (optional)
     * @return [kotlin.collections.List<ShoppingListSummaryDTO>]
     */
    @GET("shopping-lists")
    suspend fun listShoppingLists(@Query("status") status: StatusListShoppingLists? = null, @Query("storeId") storeId: kotlin.String? = null, @Query("from") from: kotlin.String? = null, @Query("to") to: kotlin.String? = null): Response<kotlin.collections.List<ShoppingListSummaryDTO>>

    /**
     * List the user&#39;s saved stores
     * 
     * Responses:
     *  - 200: 
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @return [kotlin.collections.List<StoreDTO>]
     */
    @GET("stores")
    suspend fun listStores(): Response<kotlin.collections.List<StoreDTO>>

    /**
     * List an item&#39;s valuations, newest first
     * 
     * Responses:
     *  - 200: 
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @return [kotlin.collections.List<ValuationDTO>]
     */
    @GET("assets/{id}/valuations")
    suspend fun listValuations(@Path("id") id: kotlin.String): Response<kotlin.collections.List<ValuationDTO>>

    /**
     * Sign in with username (or email) and password; sets the session cookie
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param loginRequest  (optional)
     * @return [UserResponse]
     */
    @POST("auth/login")
    suspend fun login(@Body loginRequest: LoginRequest? = null): Response<UserResponse>

    /**
     * End the current session and clear the cookie
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `Cookie`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param cookie  (optional)
     * @return [LogoutResponse]
     */
    @POST("auth/logout")
    suspend fun logout(@Header("Cookie") cookie: kotlin.String? = null): Response<LogoutResponse>

    /**
     * Sign out everywhere by revoking every active session for the signed-in user
     * 
     * Responses:
     *  - 200: 
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @return [LogoutResponse]
     */
    @POST("auth/logout-all")
    suspend fun logoutAll(): Response<LogoutResponse>

    /**
     * The signed-in user
     * 
     * Responses:
     *  - 200: 
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @return [UserResponse]
     */
    @GET("auth/me")
    suspend fun me(): Response<UserResponse>

    /**
     * Change some of name, category and notes (notes: null clears) (403 without a current investor profile)
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @param patchAssetRequest  (optional)
     * @return [AssetDTO]
     */
    @PATCH("assets/{id}")
    suspend fun patchAsset(@Path("id") id: kotlin.String, @Body patchAssetRequest: PatchAssetRequest? = null): Response<AssetDTO>

    /**
     * Change some fields of an expense (description: null clears) (403 without a current investor profile)
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @param patchExpenseRequest  (optional)
     * @return [ExpenseDTO]
     */
    @PATCH("expenses/{id}")
    suspend fun patchExpense(@Path("id") id: kotlin.String, @Body patchExpenseRequest: PatchExpenseRequest? = null): Response<ExpenseDTO>

    /**
     * Change some of the user&#39;s preferences
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param patchPreferencesRequest  (optional)
     * @return [Preferences]
     */
    @PATCH("preferences")
    suspend fun patchPreferences(@Body patchPreferencesRequest: PatchPreferencesRequest? = null): Response<Preferences>

    /**
     * Update some fields of a product (403 without a current investor profile)
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @param patchProductRequest  (optional)
     * @return [ProductDTO]
     */
    @PATCH("products/{id}")
    suspend fun patchProduct(@Path("id") id: kotlin.String, @Body patchProductRequest: PatchProductRequest? = null): Response<ProductDTO>

    /**
     * Update quantity, prices, purchased state or notes on an item (403 without a current investor profile)
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 404: `id` or `itemId` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @param itemId 
     * @param patchShoppingItemRequest  (optional)
     * @return [ShoppingListItemDTO]
     */
    @PATCH("shopping-lists/{id}/items/{itemId}")
    suspend fun patchShoppingItem(@Path("id") id: kotlin.String, @Path("itemId") itemId: kotlin.String, @Body patchShoppingItemRequest: PatchShoppingItemRequest? = null): Response<ShoppingListItemDTO>

    /**
     * Update some header fields of a shopping list (403 without a current investor profile)
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @param patchShoppingListRequest  (optional)
     * @return [ShoppingListDetailDTO]
     */
    @PATCH("shopping-lists/{id}")
    suspend fun patchShoppingList(@Path("id") id: kotlin.String, @Body patchShoppingListRequest: PatchShoppingListRequest? = null): Response<ShoppingListDetailDTO>

    /**
     * Update some fields of a store (403 without a current investor profile)
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @param patchStoreRequest  (optional)
     * @return [StoreDTO]
     */
    @PATCH("stores/{id}")
    suspend fun patchStore(@Path("id") id: kotlin.String, @Body patchStoreRequest: PatchStoreRequest? = null): Response<StoreDTO>

    /**
     * Change some of value, date and note (note: null clears) (403 without a current investor profile)
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 404: `id` or `valuationId` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @param valuationId 
     * @param patchValuationRequest  (optional)
     * @return [ValuationDTO]
     */
    @PATCH("assets/{id}/valuations/{valuationId}")
    suspend fun patchValuation(@Path("id") id: kotlin.String, @Path("valuationId") valuationId: kotlin.String, @Body patchValuationRequest: PatchValuationRequest? = null): Response<ValuationDTO>

    /**
     * Replace the user&#39;s preferences
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param preferences  (optional)
     * @return [Preferences]
     */
    @PUT("preferences")
    suspend fun putPreferences(@Body preferences: Preferences? = null): Response<Preferences>

    /**
     * Self-service account registration (invite-gated or open depending on server config)
     * 
     * Responses:
     *  - 201: 
     *  - 400: Invalid `body`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param registerRequest  (optional)
     * @return [RegisterResponse]
     */
    @POST("auth/register")
    suspend fun register(@Body registerRequest: RegisterRequest? = null): Response<RegisterResponse>

    /**
     * Reopen a completed shopping list for editing (403 without a current investor profile)
     * 
     * Responses:
     *  - 200: 
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @return [ShoppingListDetailDTO]
     */
    @POST("shopping-lists/{id}/reopen")
    suspend fun reopenShoppingList(@Path("id") id: kotlin.String): Response<ShoppingListDetailDTO>

    /**
     * Verify password and issue a short-lived single-use token to confirm account deletion
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param deleteConfirmationRequest  (optional)
     * @return [DeleteConfirmationResponse]
     */
    @POST("account/delete-confirmation")
    suspend fun requestDeleteConfirmation(@Body deleteConfirmationRequest: DeleteConfirmationRequest? = null): Response<DeleteConfirmationResponse>

    /**
     * Resend the email verification link for the signed-in user
     * 
     * Responses:
     *  - 200: 
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @return [LogoutResponse]
     */
    @POST("auth/resend-verification")
    suspend fun resendVerification(): Response<LogoutResponse>

    /**
     * Reset password using a single-use token and revoke all existing sessions
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param resetPasswordRequest  (optional)
     * @return [LogoutResponse]
     */
    @POST("auth/reset-password")
    suspend fun resetPassword(@Body resetPasswordRequest: ResetPasswordRequest? = null): Response<LogoutResponse>

    /**
     * Resolve a pending nudge (avoided, spent, or dismissed) and credit rescued cash when avoided
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @param resolveNudgeRequest  (optional)
     * @return [NudgeLogDTO]
     */
    @POST("nudges/{id}/resolve")
    suspend fun resolveNudge(@Path("id") id: kotlin.String, @Body resolveNudgeRequest: ResolveNudgeRequest? = null): Response<NudgeLogDTO>

    /**
     * Replace name, category and notes (403 without a current investor profile)
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @param updateAssetRequest  (optional)
     * @return [AssetDTO]
     */
    @PUT("assets/{id}")
    suspend fun updateAsset(@Path("id") id: kotlin.String, @Body updateAssetRequest: UpdateAssetRequest? = null): Response<AssetDTO>

    /**
     * Replace an expense (403 without a current investor profile)
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @param expenseRequest  (optional)
     * @return [ExpenseDTO]
     */
    @PUT("expenses/{id}")
    suspend fun updateExpense(@Path("id") id: kotlin.String, @Body expenseRequest: ExpenseRequest? = null): Response<ExpenseDTO>

    /**
     * Replace a product&#39;s name, brand, presentation and default unit (403 without a current investor profile)
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @param productRequest  (optional)
     * @return [ProductDTO]
     */
    @PUT("products/{id}")
    suspend fun updateProduct(@Path("id") id: kotlin.String, @Body productRequest: ProductRequest? = null): Response<ProductDTO>

    /**
     * Replace the profile
     * 
     * Responses:
     *  - 204: 
     *  - 400: Invalid `body`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param profileDTO  (optional)
     * @return [Unit]
     */
    @PUT("profile")
    suspend fun updateProfile(@Body profileDTO: ProfileDTO? = null): Response<Unit>

    /**
     * Replace a shopping list item (403 without a current investor profile)
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 404: `id` or `itemId` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @param itemId 
     * @param updateShoppingItemRequest  (optional)
     * @return [ShoppingListItemDTO]
     */
    @PUT("shopping-lists/{id}/items/{itemId}")
    suspend fun updateShoppingItem(@Path("id") id: kotlin.String, @Path("itemId") itemId: kotlin.String, @Body updateShoppingItemRequest: UpdateShoppingItemRequest? = null): Response<ShoppingListItemDTO>

    /**
     * Replace a shopping list&#39;s header fields (403 without a current investor profile)
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @param updateShoppingListRequest  (optional)
     * @return [ShoppingListDetailDTO]
     */
    @PUT("shopping-lists/{id}")
    suspend fun updateShoppingList(@Path("id") id: kotlin.String, @Body updateShoppingListRequest: UpdateShoppingListRequest? = null): Response<ShoppingListDetailDTO>

    /**
     * Replace a store&#39;s details (403 without a current investor profile)
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 404: `id` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @param storeRequest  (optional)
     * @return [StoreDTO]
     */
    @PUT("stores/{id}")
    suspend fun updateStore(@Path("id") id: kotlin.String, @Body storeRequest: StoreRequest? = null): Response<StoreDTO>

    /**
     * Replace a valuation&#39;s value, date and note (403 without a current investor profile)
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 404: `id` or `valuationId` not found
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param id 
     * @param valuationId 
     * @param valuationRequest  (optional)
     * @return [ValuationDTO]
     */
    @PUT("assets/{id}/valuations/{valuationId}")
    suspend fun updateValuation(@Path("id") id: kotlin.String, @Path("valuationId") valuationId: kotlin.String, @Body valuationRequest: ValuationRequest? = null): Response<ValuationDTO>

    /**
     * Create or update the North Star savings goal and monitored spending categories
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param upsertNudgeGoalRequest  (optional)
     * @return [NudgeGoalDTO]
     */
    @PUT("nudges/goal")
    suspend fun upsertNudgeGoal(@Body upsertNudgeGoalRequest: UpsertNudgeGoalRequest? = null): Response<NudgeGoalDTO>

    /**
     * Verify an email address using a single-use verification token
     * 
     * Responses:
     *  - 200: 
     *  - 400: Invalid `body`
     *  - 0: Error response (any 4xx/5xx status)
     *
     * @param verifyEmailRequest  (optional)
     * @return [LogoutResponse]
     */
    @POST("auth/verify-email")
    suspend fun verifyEmail(@Body verifyEmailRequest: VerifyEmailRequest? = null): Response<LogoutResponse>

}
