package com.mtirao.personalfinancial.core.network

import com.mtirao.personalfinancial.api.apis.DefaultApi
import com.mtirao.personalfinancial.api.models.AccountExportDTO
import com.mtirao.personalfinancial.api.models.AssessmentRequest
import com.mtirao.personalfinancial.api.models.AssetDTO
import com.mtirao.personalfinancial.api.models.ChangePasswordRequest
import com.mtirao.personalfinancial.api.models.CreateAssetRequest
import com.mtirao.personalfinancial.api.models.CreateShoppingItemRequest
import com.mtirao.personalfinancial.api.models.CreateShoppingListRequest
import com.mtirao.personalfinancial.api.models.DeleteConfirmationRequest
import com.mtirao.personalfinancial.api.models.EquityInsightDTO
import com.mtirao.personalfinancial.api.models.ExpenseDTO
import com.mtirao.personalfinancial.api.models.ExpenseRequest
import com.mtirao.personalfinancial.api.models.ForgotPasswordRequest
import com.mtirao.personalfinancial.api.models.InvestorProfileDTO
import com.mtirao.personalfinancial.api.models.LoginRequest
import com.mtirao.personalfinancial.api.models.NudgeDashboardDTO
import com.mtirao.personalfinancial.api.models.NudgeGoalDTO
import com.mtirao.personalfinancial.api.models.NudgeLogDTO
import com.mtirao.personalfinancial.api.models.NudgePredictionDTO
import com.mtirao.personalfinancial.api.models.PriceObservationDTO
import com.mtirao.personalfinancial.api.models.ProductDTO
import com.mtirao.personalfinancial.api.models.ProductPriceComparisonDTO
import com.mtirao.personalfinancial.api.models.ProductRequest
import com.mtirao.personalfinancial.api.models.ProfileDTO
import com.mtirao.personalfinancial.api.models.RegisterRequest
import com.mtirao.personalfinancial.api.models.RegistrationMode as ApiRegistrationMode
import com.mtirao.personalfinancial.api.models.ResetPasswordRequest
import com.mtirao.personalfinancial.api.models.ResolveNudgeRequest
import com.mtirao.personalfinancial.api.models.RiskClusterDTO
import com.mtirao.personalfinancial.api.models.ShoppingListDetailDTO
import com.mtirao.personalfinancial.api.models.ShoppingListItemDTO
import com.mtirao.personalfinancial.api.models.ShoppingListSummaryDTO
import com.mtirao.personalfinancial.api.models.StoreDTO
import com.mtirao.personalfinancial.api.models.StorePriceSummaryDTO
import com.mtirao.personalfinancial.api.models.StoreRequest
import com.mtirao.personalfinancial.api.models.UpdateAssetRequest
import com.mtirao.personalfinancial.api.models.UpdateShoppingItemRequest
import com.mtirao.personalfinancial.api.models.UpdateShoppingListRequest
import com.mtirao.personalfinancial.api.models.UpsertNudgeGoalRequest
import com.mtirao.personalfinancial.api.models.UserDTO
import com.mtirao.personalfinancial.api.models.ValuationDTO
import com.mtirao.personalfinancial.api.models.ValuationRequest
import com.mtirao.personalfinancial.api.models.VerifyEmailRequest
import com.mtirao.personalfinancial.core.model.AccountExportPayload
import com.mtirao.personalfinancial.core.model.AllocationTarget
import com.mtirao.personalfinancial.core.model.AssessmentInput
import com.mtirao.personalfinancial.core.model.Asset
import com.mtirao.personalfinancial.core.model.AssetCategory
import com.mtirao.personalfinancial.core.model.AssetKind
import com.mtirao.personalfinancial.core.model.AuthConfig
import com.mtirao.personalfinancial.core.model.CategoryTotal
import com.mtirao.personalfinancial.core.model.CreateAssetInput
import com.mtirao.personalfinancial.core.model.CreateShoppingItemInput
import com.mtirao.personalfinancial.core.model.CreateShoppingListInput
import com.mtirao.personalfinancial.core.model.CreateValuationInput
import com.mtirao.personalfinancial.core.model.EquityIndicators
import com.mtirao.personalfinancial.core.model.EquityAiProvider
import com.mtirao.personalfinancial.core.model.EquityInsight
import com.mtirao.personalfinancial.core.model.EquitySignal
import com.mtirao.personalfinancial.core.model.Expense
import com.mtirao.personalfinancial.core.model.ExpenseCategory
import com.mtirao.personalfinancial.core.model.ExpenseInput
import com.mtirao.personalfinancial.core.model.ExperienceLevel
import com.mtirao.personalfinancial.core.model.FinancialCapacity
import com.mtirao.personalfinancial.core.model.FxInfo
import com.mtirao.personalfinancial.core.model.FxRates
import com.mtirao.personalfinancial.core.model.InvestorProfile
import com.mtirao.personalfinancial.core.model.LoginCredentials
import com.mtirao.personalfinancial.core.model.MarketDropReaction
import com.mtirao.personalfinancial.core.model.NetWorthPoint
import com.mtirao.personalfinancial.core.model.NetWorthSummary
import com.mtirao.personalfinancial.core.model.NudgeDashboard
import com.mtirao.personalfinancial.core.model.NudgeGoal
import com.mtirao.personalfinancial.core.model.NudgeLog
import com.mtirao.personalfinancial.core.model.NudgeOutcome
import com.mtirao.personalfinancial.core.model.NudgePrediction
import com.mtirao.personalfinancial.core.model.NudgeStats
import com.mtirao.personalfinancial.core.model.NudgeTriggerTime
import com.mtirao.personalfinancial.core.model.Preferences
import com.mtirao.personalfinancial.core.model.PriceObservation
import com.mtirao.personalfinancial.core.model.PricingUnit
import com.mtirao.personalfinancial.core.model.Product
import com.mtirao.personalfinancial.core.model.ProductInput
import com.mtirao.personalfinancial.core.model.ProductPriceComparison
import com.mtirao.personalfinancial.core.model.Profile
import com.mtirao.personalfinancial.core.model.RegisterInput
import com.mtirao.personalfinancial.core.model.RegisterResult
import com.mtirao.personalfinancial.core.model.RegistrationMode
import com.mtirao.personalfinancial.core.model.ResolveNudgeInput
import com.mtirao.personalfinancial.core.model.RiskCluster
import com.mtirao.personalfinancial.core.model.RiskTier
import com.mtirao.personalfinancial.core.model.RiskTolerance
import com.mtirao.personalfinancial.core.model.SharedShoppingItem
import com.mtirao.personalfinancial.core.model.SharedShoppingList
import com.mtirao.personalfinancial.core.model.SharedShoppingProduct
import com.mtirao.personalfinancial.core.model.SharedShoppingStore
import com.mtirao.personalfinancial.core.model.ShoppingListDetail
import com.mtirao.personalfinancial.core.model.ShoppingListItem
import com.mtirao.personalfinancial.core.model.ShoppingListShareInfo
import com.mtirao.personalfinancial.core.model.ShoppingListStatus
import com.mtirao.personalfinancial.core.model.ShoppingListSummary
import com.mtirao.personalfinancial.core.model.Store
import com.mtirao.personalfinancial.core.model.StoreInput
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.math.BigDecimal
import com.mtirao.personalfinancial.core.model.StorePriceSummary
import com.mtirao.personalfinancial.core.model.UpdateAssetInput
import com.mtirao.personalfinancial.core.model.UpdateShoppingItemInput
import com.mtirao.personalfinancial.core.model.UpdateShoppingListInput
import com.mtirao.personalfinancial.core.model.UpsertNudgeGoalInput
import com.mtirao.personalfinancial.core.model.User
import com.mtirao.personalfinancial.core.model.Valuation
import com.mtirao.personalfinancial.core.model.toApiDecimal
import com.mtirao.personalfinancial.core.outbox.ExpenseSyncApi
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.time.LocalDate
import com.mtirao.personalfinancial.api.models.AllocationTarget as ApiAllocationTarget
import com.mtirao.personalfinancial.api.models.EquitySignal as ApiEquitySignal
import com.mtirao.personalfinancial.api.models.ExperienceLevel as ApiExperienceLevel
import com.mtirao.personalfinancial.api.models.FinancialCapacity as ApiFinancialCapacity
import com.mtirao.personalfinancial.api.models.HoldingKind as ApiHoldingKind
import com.mtirao.personalfinancial.api.models.MarketDropReaction as ApiMarketDropReaction
import com.mtirao.personalfinancial.api.models.NetWorthSummary as ApiNetWorthSummary
import com.mtirao.personalfinancial.api.models.Preferences as ApiPreferences
import com.mtirao.personalfinancial.api.models.PricingUnit as ApiPricingUnit
import com.mtirao.personalfinancial.api.models.RiskTier as ApiRiskTier
import com.mtirao.personalfinancial.api.models.RiskTolerance as ApiRiskTolerance
import com.mtirao.personalfinancial.api.models.ShoppingListStatus as ApiShoppingListStatus

/**
 * Facade over the OpenAPI-generated Retrofit client ([WanakaApiClient]), mapping generated
 * DTOs to clean app domain models. Exact mirror of iOS `BFFAPI.swift`.
 */
class BffApi(val client: WanakaApiClient) : ExpenseSyncApi {

    // MARK: Auth (cookie session)

    suspend fun login(credentials: LoginCredentials): User {
        return try {
            val response = client.call {
                it.login(
                    LoginRequest(
                        password = credentials.password,
                        rememberMe = credentials.rememberMe,
                        username = credentials.username,
                    )
                )
            }
            response.user.toDomain()
        } catch (error: ApiError) {
            if (error.status == 401) {
                throw ApiError(status = 401, code = error.code, message = "Incorrect username or password")
            }
            if (error.status == null || error.status >= 500) {
                throw ApiError(
                    status = error.status,
                    code = error.code,
                    message = "The sign-in service is unavailable right now. Please try again in a moment.",
                )
            }
            throw error
        }
    }

    suspend fun currentUser(): User? {
        return try {
            client.call { it.me() }.user.toDomain()
        } catch (error: ApiError) {
            if (error.isUnauthorized) null else throw error
        }
    }

    suspend fun authConfig(): AuthConfig {
        val dto = client.call { it.authConfig() }
        val mode = when (dto.registrationMode) {
            ApiRegistrationMode.invite -> RegistrationMode.INVITE
            ApiRegistrationMode.open -> RegistrationMode.OPEN
            ApiRegistrationMode.closed -> RegistrationMode.CLOSED
        }
        return AuthConfig(
            registrationMode = mode,
            emailVerificationRequired = dto.emailVerificationRequired,
        )
    }

    suspend fun register(input: RegisterInput): RegisterResult {
        val trimmedInvite = input.inviteCode?.trim()?.ifEmpty { null }
        val dto = client.call {
            it.register(
                RegisterRequest(
                    email = input.email,
                    password = input.password,
                    inviteCode = trimmedInvite,
                    rememberMe = input.rememberMe,
                )
            )
        }
        return RegisterResult(
            user = dto.user.toDomain(),
            emailVerificationRequired = dto.emailVerificationRequired,
            signedIn = dto.signedIn,
        )
    }

    suspend fun verifyEmail(token: String) {
        client.call { it.verifyEmail(VerifyEmailRequest(token = token)) }
    }

    suspend fun resendVerification() {
        client.call { it.resendVerification() }
    }

    suspend fun forgotPassword(email: String) {
        client.call { it.forgotPassword(ForgotPasswordRequest(email = email)) }
    }

    suspend fun resetPassword(token: String, newPassword: String) {
        client.call { it.resetPassword(ResetPasswordRequest(token = token, newPassword = newPassword)) }
    }

    suspend fun changePassword(currentPassword: String, newPassword: String) {
        client.call {
            it.changePassword(
                ChangePasswordRequest(
                    currentPassword = currentPassword,
                    newPassword = newPassword,
                )
            )
        }
    }

    suspend fun logout() {
        client.call { it.logout() }
    }

    suspend fun logoutAll() {
        client.call { it.logoutAll() }
    }

    suspend fun exportAccountData(): AccountExportPayload {
        val response = client.callResponse { it.exportAccount() }
        val body = response.body() ?: throw ApiError.DECODING
        val prettyJson = Json(client.json) { prettyPrint = true }
        val encoded = prettyJson.encodeToString(AccountExportDTO.serializer(), body)
        val disposition = response.headers()["Content-Disposition"]
        val filename = parseExportFilename(disposition)
            ?: "wanaka-account-export-${LocalDate.now()}.json"
        return AccountExportPayload(json = encoded, filename = filename)
    }

    private fun parseExportFilename(disposition: String?): String? {
        if (disposition.isNullOrBlank()) return null
        val match = Regex("""filename="?([^";]+)"?""", RegexOption.IGNORE_CASE).find(disposition)
        return match?.groupValues?.getOrNull(1)?.trim()?.takeIf { it.isNotEmpty() }
    }

    suspend fun deleteAccount(password: String) {
        val confirmation = client.call {
            it.requestDeleteConfirmation(DeleteConfirmationRequest(password = password))
        }
        client.call {
            it.deleteAccount(xDeleteConfirmation = confirmation.confirmationToken)
        }
    }

    // MARK: Profile

    suspend fun profile(): Profile? {
        return try {
            client.call { it.getProfile() }.toDomain()
        } catch (error: ApiError) {
            if (error.status == 404) null else throw error
        }
    }

    suspend fun createProfile(profile: Profile) {
        client.callNoContent { it.createProfile(profile.toDto()) }
    }

    suspend fun updateProfile(profile: Profile) {
        client.callNoContent { it.updateProfile(profile.toDto()) }
    }

    // MARK: Net Worth

    suspend fun netWorth(currency: String): NetWorthSummary =
        client.call { it.getNetWorth(currency = currency) }.toDomain()

    // MARK: Assets & Valuations

    suspend fun assets(kind: AssetKind? = null): List<Asset> {
        val queryKind = when (kind) {
            AssetKind.ASSET -> DefaultApi.KindListAssets.asset
            AssetKind.LIABILITY -> DefaultApi.KindListAssets.liability
            null -> null
        }
        return client.call { it.listAssets(kind = queryKind) }.map { it.toDomain() }
    }

    suspend fun asset(id: String): Asset =
        client.call { it.getAsset(id = id) }.toDomain()

    suspend fun createAsset(input: CreateAssetInput): Asset =
        client.call { it.createAsset(input.toDto()) }.toDomain()

    suspend fun updateAsset(id: String, input: UpdateAssetInput): Asset =
        client.call { it.updateAsset(id = id, updateAssetRequest = input.toDto()) }.toDomain()

    suspend fun deleteAsset(id: String) {
        client.callNoContent { it.deleteAsset(id = id) }
    }

    suspend fun valuations(assetId: String): List<Valuation> =
        client.call { it.listValuations(id = assetId) }.map { it.toDomain() }

    suspend fun addValuation(assetId: String, input: CreateValuationInput): Valuation =
        client.call { it.createValuation(id = assetId, valuationRequest = input.toDto()) }.toDomain()

    suspend fun updateValuation(assetId: String, valuationId: String, input: CreateValuationInput): Valuation =
        client.call {
            it.updateValuation(id = assetId, valuationId = valuationId, valuationRequest = input.toDto())
        }.toDomain()

    suspend fun deleteValuation(assetId: String, valuationId: String) {
        client.callNoContent { it.deleteValuation(id = assetId, valuationId = valuationId) }
    }

    // MARK: Equity Insights

    suspend fun analyzeEquity(ticker: String, ai: Boolean = true): EquityInsight {
        val normalized = ticker.trim().uppercase()
        return client.call { it.analyzeEquity(ticker = normalized, ai = ai) }.toDomain()
    }

    suspend fun analyzeDefaultEquities(ai: Boolean = false): List<EquityInsight> =
        client.call { it.analyzeDefaultEquities(ai = ai) }.map { it.toDomain() }

    // MARK: Investor Profile

    suspend fun investorProfile(): InvestorProfile? {
        return try {
            client.call { it.getInvestorProfile() }.toDomain()
        } catch (error: ApiError) {
            if (error.status == 404) null else throw error
        }
    }

    suspend fun assessInvestorProfile(input: AssessmentInput): InvestorProfile =
        client.call { it.assessInvestorProfile(input.toDto()) }.toDomain()

    // MARK: Expenses

    override suspend fun expenses(from: String, to: String): List<Expense> =
        client.call { it.listExpenses(from = from, to = to) }.map { it.toDomain() }

    override suspend fun createExpense(input: ExpenseInput): Expense =
        client.call { it.createExpense(input.toDto()) }.toDomain()

    suspend fun updateExpense(id: String, input: ExpenseInput): Expense =
        client.call { it.updateExpense(id = id, expenseRequest = input.toDto()) }.toDomain()

    suspend fun deleteExpense(id: String) {
        client.callNoContent { it.deleteExpense(id = id) }
    }

    // MARK: Behavioral Nudges

    suspend fun nudgeDashboard(): NudgeDashboard =
        client.call { it.getNudgeDashboard() }.toDomain()

    suspend fun saveNudgeGoal(input: UpsertNudgeGoalInput): NudgeGoal =
        client.call { it.upsertNudgeGoal(input.toDto()) }.toDomain()

    suspend fun analyzeNudges(tzOffsetMinutes: Int, lookbackDays: Int? = null): NudgePrediction =
        client.call {
            it.analyzeNudges(tzOffsetMinutes = tzOffsetMinutes, lookbackDays = lookbackDays)
        }.toDomain()

    suspend fun nudgeHistory(limit: Int? = null): List<NudgeLog> =
        client.call { it.listNudgeHistory(limit = limit) }.map { it.toDomain() }

    suspend fun resolveNudge(id: String, input: ResolveNudgeInput): NudgeLog =
        client.call { it.resolveNudge(id = id, resolveNudgeRequest = input.toDto()) }.toDomain()

    // MARK: Preferences & FX

    suspend fun preferences(): Preferences {
        val dto = client.call { it.getPreferences() }
        return Preferences(
            baseCurrency = dto.baseCurrency,
            equityAiProvider = EquityAiProvider.fromWire(dto.equityAiProvider),
            equityAiModel = dto.equityAiModel,
        )
    }

    suspend fun updatePreferences(preferences: Preferences): Preferences {
        val saved = client.call {
            it.putPreferences(
                ApiPreferences(
                    baseCurrency = preferences.baseCurrency,
                    equityAiModel = preferences.equityAiModel,
                    equityAiProvider = preferences.equityAiProvider.wire,
                ),
            )
        }
        return Preferences(
            baseCurrency = saved.baseCurrency,
            equityAiProvider = EquityAiProvider.fromWire(saved.equityAiProvider),
            equityAiModel = saved.equityAiModel,
        )
    }

    suspend fun fxRates(base: String): FxRates {
        val dto = client.call { it.getFxRates(base = base) }
        return FxRates(base = dto.base, asOf = dto.asOf, source = dto.source, rates = dto.rates)
    }

    // MARK: Stores

    suspend fun stores(): List<Store> =
        client.call { it.listStores() }.map { it.toDomain() }

    suspend fun createStore(input: StoreInput): Store =
        client.call { it.createStore(input.toDto()) }.toDomain()

    suspend fun updateStore(id: String, input: StoreInput): Store =
        client.call { it.updateStore(id = id, storeRequest = input.toDto()) }.toDomain()

    suspend fun deleteStore(id: String) {
        client.callNoContent { it.deleteStore(id = id) }
    }

    // MARK: Products & Price Comparison

    suspend fun products(query: String? = null): List<Product> {
        val q = query?.trim()?.ifEmpty { null }
        return client.call { it.listProducts(q = q) }.map { it.toDomain() }
    }

    suspend fun createProduct(input: ProductInput): Product =
        client.call { it.createProduct(input.toDto()) }.toDomain()

    suspend fun updateProduct(id: String, input: ProductInput): Product =
        client.call { it.updateProduct(id = id, productRequest = input.toDto()) }.toDomain()

    suspend fun deleteProduct(id: String) {
        client.callNoContent { it.deleteProduct(id = id) }
    }

    suspend fun productPrices(id: String, currency: String): ProductPriceComparison =
        client.call { it.getProductPrices(id = id, currency = currency) }.toDomain()

    // MARK: Shopping Lists & Items

    suspend fun shoppingLists(
        status: ShoppingListStatus? = null,
        storeId: String? = null,
        from: String? = null,
        to: String? = null,
    ): List<ShoppingListSummary> {
        val queryStatus = when (status) {
            ShoppingListStatus.OPEN -> DefaultApi.StatusListShoppingLists.`open`
            ShoppingListStatus.COMPLETED -> DefaultApi.StatusListShoppingLists.completed
            null -> null
        }
        return client.call {
            it.listShoppingLists(status = queryStatus, storeId = storeId, from = from, to = to)
        }.map { it.toDomain() }
    }

    suspend fun shoppingList(id: String): ShoppingListDetail =
        client.call { it.getShoppingList(id = id) }.toDomain()

    suspend fun createShoppingList(input: CreateShoppingListInput): ShoppingListDetail =
        client.call { it.createShoppingList(input.toDto()) }.toDomain()

    suspend fun updateShoppingList(id: String, input: UpdateShoppingListInput): ShoppingListDetail =
        client.call { it.updateShoppingList(id = id, updateShoppingListRequest = input.toDto()) }.toDomain()

    suspend fun deleteShoppingList(id: String, deleteExpense: Boolean = false) {
        client.callNoContent { it.deleteShoppingList(id = id, deleteExpense = deleteExpense) }
    }

    suspend fun completeShoppingList(id: String): ShoppingListDetail =
        client.call { it.completeShoppingList(id = id) }.toDomain()

    suspend fun reopenShoppingList(id: String): ShoppingListDetail =
        client.call { it.reopenShoppingList(id = id) }.toDomain()

    suspend fun duplicateShoppingList(id: String): ShoppingListDetail =
        client.call { it.duplicateShoppingList(id = id) }.toDomain()

    suspend fun addShoppingItem(listId: String, input: CreateShoppingItemInput): ShoppingListItem =
        client.call { it.createShoppingItem(id = listId, createShoppingItemRequest = input.toDto()) }.toDomain()

    suspend fun updateShoppingItem(
        listId: String,
        itemId: String,
        input: UpdateShoppingItemInput,
    ): ShoppingListItem =
        client.call {
            it.updateShoppingItem(id = listId, itemId = itemId, updateShoppingItemRequest = input.toDto())
        }.toDomain()

    suspend fun deleteShoppingItem(listId: String, itemId: String) {
        client.callNoContent { it.deleteShoppingItem(id = listId, itemId = itemId) }
    }

    // MARK: Shared Shopping Lists (owner share management & public guest access)

    suspend fun shareShoppingList(id: String): ShoppingListShareInfo {
        val raw = client.rawRequest("POST", "shopping-lists/$id/share")
        val obj = parseJsonObject(raw)
        return ShoppingListShareInfo(
            shareToken = obj["shareToken"]?.jsonPrimitive?.contentOrNull ?: throw ApiError.DECODING,
            shareUrl = obj["shareUrl"]?.jsonPrimitive?.contentOrNull ?: throw ApiError.DECODING,
            sharedAt = obj["sharedAt"]?.jsonPrimitive?.contentOrNull.orEmpty(),
        )
    }

    suspend fun revokeShoppingListShare(id: String) {
        client.rawRequest("DELETE", "shopping-lists/$id/share")
    }

    suspend fun sharedShoppingList(token: String): SharedShoppingList {
        val raw = client.rawRequest("GET", "shared/shopping-lists/$token")
        return parseSharedShoppingList(parseJsonObject(raw))
    }

    suspend fun updateSharedShoppingItem(
        token: String,
        itemId: String,
        purchased: Boolean? = null,
        unitPrice: BigDecimal? = null,
        includeUnitPrice: Boolean = false,
        totalPrice: BigDecimal? = null,
        includeTotalPrice: Boolean = false,
    ): SharedShoppingItem {
        val body = buildJsonObject {
            if (purchased != null) put("purchased", JsonPrimitive(purchased))
            if (includeUnitPrice) {
                put("unitPrice", unitPrice?.let { JsonPrimitive(it.toDouble()) } ?: JsonNull)
            }
            if (includeTotalPrice) {
                put("totalPrice", totalPrice?.let { JsonPrimitive(it.toDouble()) } ?: JsonNull)
            }
        }.toString()
        val raw = client.rawRequest("PATCH", "shared/shopping-lists/$token/items/$itemId", body)
        return parseSharedShoppingItem(parseJsonObject(raw))
    }

    private fun parseJsonObject(raw: String): JsonObject =
        runCatching { client.json.parseToJsonElement(raw).jsonObject }.getOrNull() ?: throw ApiError.DECODING

    private fun parseDecimal(obj: JsonObject, key: String): BigDecimal? {
        val prim = obj[key] as? JsonPrimitive ?: return null
        if (prim is JsonNull) return null
        return runCatching { BigDecimal(prim.content) }.getOrNull()
    }

    private fun parseSharedShoppingItem(obj: JsonObject): SharedShoppingItem {
        val prodObj = obj["product"]?.jsonObject ?: throw ApiError.DECODING
        val defaultUnitRaw = prodObj["defaultUnit"]?.jsonPrimitive?.contentOrNull ?: "unit"
        val unitRaw = obj["unit"]?.jsonPrimitive?.contentOrNull ?: "unit"
        return SharedShoppingItem(
            id = obj["id"]?.jsonPrimitive?.contentOrNull ?: throw ApiError.DECODING,
            product = SharedShoppingProduct(
                name = prodObj["name"]?.jsonPrimitive?.contentOrNull ?: throw ApiError.DECODING,
                brand = prodObj["brand"]?.jsonPrimitive?.contentOrNull,
                presentation = prodObj["presentation"]?.jsonPrimitive?.contentOrNull,
                defaultUnit = PricingUnit.fromRawValue(defaultUnitRaw),
            ),
            unit = PricingUnit.fromRawValue(unitRaw),
            quantity = parseDecimal(obj, "quantity") ?: BigDecimal.ONE,
            unitPrice = parseDecimal(obj, "unitPrice"),
            totalPrice = parseDecimal(obj, "totalPrice"),
            purchased = obj["purchased"]?.jsonPrimitive?.booleanOrNull ?: false,
            notes = obj["notes"]?.jsonPrimitive?.contentOrNull,
            position = obj["position"]?.jsonPrimitive?.intOrNull ?: 0,
        )
    }

    private fun parseSharedShoppingList(obj: JsonObject): SharedShoppingList {
        val storeObj = obj["store"]?.jsonObject ?: throw ApiError.DECODING
        val items = obj["items"]?.jsonArray?.map { parseSharedShoppingItem(it.jsonObject) } ?: emptyList()
        val statusRaw = obj["status"]?.jsonPrimitive?.contentOrNull ?: "open"
        val catRaw = obj["category"]?.jsonPrimitive?.contentOrNull ?: "groceries"
        return SharedShoppingList(
            shareToken = obj["shareToken"]?.jsonPrimitive?.contentOrNull ?: throw ApiError.DECODING,
            title = obj["title"]?.jsonPrimitive?.contentOrNull,
            store = SharedShoppingStore(
                name = storeObj["name"]?.jsonPrimitive?.contentOrNull ?: throw ApiError.DECODING,
                address = storeObj["address"]?.jsonPrimitive?.contentOrNull,
                latitude = storeObj["latitude"]?.jsonPrimitive?.doubleOrNull,
                longitude = storeObj["longitude"]?.jsonPrimitive?.doubleOrNull,
            ),
            shoppingDate = obj["shoppingDate"]?.jsonPrimitive?.contentOrNull.orEmpty(),
            currency = obj["currency"]?.jsonPrimitive?.contentOrNull ?: "USD",
            category = ExpenseCategory.fromRawValue(catRaw) ?: ExpenseCategory.GROCERIES,
            status = if (statusRaw == "completed") ShoppingListStatus.COMPLETED else ShoppingListStatus.OPEN,
            notes = obj["notes"]?.jsonPrimitive?.contentOrNull,
            itemCount = obj["itemCount"]?.jsonPrimitive?.intOrNull ?: items.size,
            purchasedCount = obj["purchasedCount"]?.jsonPrimitive?.intOrNull ?: items.count { it.purchased },
            totalAmount = parseDecimal(obj, "totalAmount") ?: BigDecimal.ZERO,
            items = items,
            sharedAt = obj["sharedAt"]?.jsonPrimitive?.contentOrNull,
        )
    }
}

// MARK: - Generated DTO <-> Domain Mappers

private fun UserDTO.toDomain(): User {
    val isEmail = username.contains("@")
    val handle = if (isEmail) username.substringBefore("@") else username
    return User(
        id = id,
        email = if (isEmail) username else "",
        name = handle.ifEmpty { "User" },
        emailVerified = emailVerified,
    )
}

private fun ProfileDTO.toDomain(): Profile = Profile(
    firstname = firstname,
    lastname = lastname,
    email = email,
    cellphone = cellphone,
    phone = phone,
    gender = gender,
    address = address,
    city = city,
)

private fun Profile.toDto(): ProfileDTO = ProfileDTO(
    address = address,
    cellphone = cellphone,
    city = city,
    email = email,
    firstname = firstname,
    gender = gender,
    lastname = lastname,
    phone = phone,
)

private fun ExpenseDTO.toDomain(): Expense {
    val cat = ExpenseCategory.fromRawValue(category) ?: throw ApiError.DECODING
    return Expense(
        id = id,
        date = date,
        spentTime = spentTime,
        amount = amount.toApiDecimal(),
        currency = currency,
        category = cat,
        description = description,
        shoppingListId = shoppingListId,
        createdAt = createdAt,
        updatedAt = updatedAt,
    )
}

private fun ExpenseInput.toDto(): ExpenseRequest = ExpenseRequest(
    amount = amount.toDouble(),
    category = category.rawValue,
    currency = currency,
    date = date,
    description = description,
    spentTime = spentTime,
)

private fun ApiHoldingKind.toDomain(): AssetKind = when (this) {
    ApiHoldingKind.asset -> AssetKind.ASSET
    ApiHoldingKind.liability -> AssetKind.LIABILITY
}

private fun AssetKind.toDto(): ApiHoldingKind = when (this) {
    AssetKind.ASSET -> ApiHoldingKind.asset
    AssetKind.LIABILITY -> ApiHoldingKind.liability
}

private fun AssetDTO.toDomain(): Asset {
    val cat = AssetCategory.fromRawValue(category) ?: throw ApiError.DECODING
    return Asset(
        id = id,
        kind = kind.toDomain(),
        name = name,
        category = cat,
        currency = currency,
        notes = notes,
        quantity = quantity?.toApiDecimal(),
        currentValue = currentValue.toApiDecimal(),
        currentValueDate = currentValueDate,
        previousValue = previousValue?.toApiDecimal(),
        createdAt = createdAt,
        updatedAt = updatedAt,
    )
}

private fun CreateAssetInput.toDto(): CreateAssetRequest = CreateAssetRequest(
    category = category.rawValue,
    currency = currency,
    kind = kind.toDto(),
    name = name,
    `value` = value.toDouble(),
    valuedAt = valuedAt,
    notes = notes,
    quantity = quantity?.toDouble(),
)

private fun UpdateAssetInput.toDto(): UpdateAssetRequest = UpdateAssetRequest(
    category = category.rawValue,
    name = name,
    notes = notes,
    quantity = quantity?.toDouble(),
)

private fun ValuationDTO.toDomain(): Valuation = Valuation(
    id = id,
    assetId = assetId,
    value = `value`.toApiDecimal(),
    valuedAt = valuedAt,
    note = note,
    createdAt = createdAt,
)

private fun CreateValuationInput.toDto(): ValuationRequest = ValuationRequest(
    `value` = value.toDouble(),
    valuedAt = valuedAt,
    note = note,
)

private fun ApiNetWorthSummary.toDomain(): NetWorthSummary = NetWorthSummary(
    currency = currency,
    asOf = asOf,
    totalAssets = totalAssets.toApiDecimal(),
    totalLiabilities = totalLiabilities.toApiDecimal(),
    totalExpenses = totalExpenses.toApiDecimal(),
    netWorth = netWorth.toApiDecimal(),
    assetCount = assetCount,
    liabilityCount = liabilityCount,
    expenseCount = expenseCount,
    byCategory = byCategory.map { row ->
        val cat = AssetCategory.fromRawValue(row.category) ?: throw ApiError.DECODING
        CategoryTotal(
            kind = row.kind.toDomain(),
            category = cat,
            value = row.`value`.toApiDecimal(),
            count = row.count,
        )
    },
    history = history.map { pt ->
        NetWorthPoint(
            date = pt.date,
            assets = pt.assets.toApiDecimal(),
            liabilities = pt.liabilities.toApiDecimal(),
            expenses = pt.expenses.toApiDecimal(),
            netWorth = pt.netWorth.toApiDecimal(),
        )
    },
    missingRates = missingRates,
    fx = FxInfo(asOf = fx.asOf, source = fx.source),
)

private fun EquityInsightDTO.toDomain(): EquityInsight = EquityInsight(
    ticker = ticker,
    signal = when (signal) {
        ApiEquitySignal.bUY -> EquitySignal.BUY
        ApiEquitySignal.hOLD -> EquitySignal.HOLD
        ApiEquitySignal.sELL -> EquitySignal.SELL
    },
    score = score,
    emoji = emoji,
    reasons = reasons,
    aiSummary = aiSummary,
    aiNote = aiNote,
    indicators = EquityIndicators(
        close = indicators.close.toApiDecimal(),
        volume = indicators.volume,
        rsi = indicators.rsi,
        macdHistogram = indicators.macdHistogram,
        macdLine = indicators.macdLine,
        macdSignal = indicators.macdSignal,
        bbUpper = indicators.bbUpper?.toApiDecimal(),
        bbLower = indicators.bbLower?.toApiDecimal(),
        bbPctB = indicators.bbPctB,
        sma50 = indicators.sma50?.toApiDecimal(),
        sma200 = indicators.sma200?.toApiDecimal(),
        volumeAvg20d = indicators.volumeAvg20d,
        volumeSpike = indicators.volumeSpike,
    ),
)

private fun ApiExperienceLevel.toDomain(): ExperienceLevel = when (this) {
    ApiExperienceLevel.beginner -> ExperienceLevel.BEGINNER
    ApiExperienceLevel.intermediate -> ExperienceLevel.INTERMEDIATE
    ApiExperienceLevel.advanced -> ExperienceLevel.ADVANCED
}

private fun ExperienceLevel.toDto(): ApiExperienceLevel = when (this) {
    ExperienceLevel.BEGINNER -> ApiExperienceLevel.beginner
    ExperienceLevel.INTERMEDIATE -> ApiExperienceLevel.intermediate
    ExperienceLevel.ADVANCED -> ApiExperienceLevel.advanced
}

private fun ApiMarketDropReaction.toDomain(): MarketDropReaction = when (this) {
    ApiMarketDropReaction.sellEverything -> MarketDropReaction.SELL_EVERYTHING
    ApiMarketDropReaction.sellSome -> MarketDropReaction.SELL_SOME
    ApiMarketDropReaction.hold -> MarketDropReaction.HOLD
    ApiMarketDropReaction.buyMore -> MarketDropReaction.BUY_MORE
}

private fun MarketDropReaction.toDto(): ApiMarketDropReaction = when (this) {
    MarketDropReaction.SELL_EVERYTHING -> ApiMarketDropReaction.sellEverything
    MarketDropReaction.SELL_SOME -> ApiMarketDropReaction.sellSome
    MarketDropReaction.HOLD -> ApiMarketDropReaction.hold
    MarketDropReaction.BUY_MORE -> ApiMarketDropReaction.buyMore
}

private fun ApiRiskTier.toDomain(): RiskTier = when (this) {
    ApiRiskTier.conservative -> RiskTier.CONSERVATIVE
    ApiRiskTier.moderate -> RiskTier.MODERATE
    ApiRiskTier.balanced -> RiskTier.BALANCED
    ApiRiskTier.growth -> RiskTier.GROWTH
    ApiRiskTier.aggressive -> RiskTier.AGGRESSIVE
}

private fun InvestorProfileDTO.toDomain(): InvestorProfile = InvestorProfile(
    capacity = FinancialCapacity(
        timeHorizonYears = capacity.timeHorizonYears,
        emergencyFundMonths = capacity.emergencyFundMonths,
        investableAmount = capacity.investableAmount.toApiDecimal(),
        monthlyContribution = capacity.monthlyContribution.toApiDecimal(),
        currency = capacity.currency,
    ),
    tolerance = RiskTolerance(
        experienceLevel = tolerance.experienceLevel.toDomain(),
        maxAcceptableLossPct = tolerance.maxAcceptableLossPct,
        marketDropReaction = tolerance.marketDropReaction.toDomain(),
        esgPreference = tolerance.esgPreference,
    ),
    capacityScore = capacityScore,
    toleranceScore = toleranceScore,
    riskScore = riskScore,
    riskTier = riskTier.toDomain(),
    targetAllocation = AllocationTarget(
        equitiesPct = targetAllocation.equitiesPct,
        fixedIncomePct = targetAllocation.fixedIncomePct,
        alternativesPct = targetAllocation.alternativesPct,
        cashPct = targetAllocation.cashPct,
    ),
    createdAt = createdAt,
    updatedAt = updatedAt,
    reviewDueAt = reviewDueAt,
    reviewRequired = reviewRequired,
)

private fun AssessmentInput.toDto(): AssessmentRequest = AssessmentRequest(
    capacity = ApiFinancialCapacity(
        currency = capacity.currency,
        emergencyFundMonths = capacity.emergencyFundMonths,
        investableAmount = capacity.investableAmount.toDouble(),
        monthlyContribution = capacity.monthlyContribution.toDouble(),
        timeHorizonYears = capacity.timeHorizonYears,
    ),
    tolerance = ApiRiskTolerance(
        esgPreference = tolerance.esgPreference,
        experienceLevel = tolerance.experienceLevel.toDto(),
        marketDropReaction = tolerance.marketDropReaction.toDto(),
        maxAcceptableLossPct = tolerance.maxAcceptableLossPct,
    ),
)

private fun NudgeGoalDTO.toDomain(): NudgeGoal = NudgeGoal(
    goalName = goalName,
    targetAmount = targetAmount.toApiDecimal(),
    currentAmount = currentAmount.toApiDecimal(),
    rescuedCashTotal = rescuedCashTotal.toApiDecimal(),
    currency = currency,
    targetCategories = targetCategories.mapNotNull(ExpenseCategory::fromRawValue),
    notificationsEnabled = notificationsEnabled,
    progressPct = progressPct,
    createdAt = createdAt,
    updatedAt = updatedAt,
)

private fun UpsertNudgeGoalInput.toDto(): UpsertNudgeGoalRequest = UpsertNudgeGoalRequest(
    currency = currency,
    goalName = goalName,
    targetAmount = targetAmount.toDouble(),
    currentAmount = currentAmount?.toDouble(),
    notificationsEnabled = notificationsEnabled,
    targetCategories = targetCategories.map { it.rawValue },
)

private fun NudgeLogDTO.toDomain(): NudgeLog {
    val cat = ExpenseCategory.fromRawValue(criticalCategory) ?: ExpenseCategory.OTHER
    return NudgeLog(
        id = id,
        criticalDay = criticalDay,
        criticalCategory = cat,
        criticalHour = criticalHour,
        triggerTime = NudgeTriggerTime(
            day = triggerTime.day,
            hour = triggerTime.hour,
            minute = triggerTime.minute,
        ),
        vulnerabilityScore = vulnerabilityScore,
        nudgeMessage = nudgeMessage,
        estimatedSaved = estimatedSaved.toApiDecimal(),
        currency = currency,
        outcome = NudgeOutcome.fromRawValue(outcome),
        actualSaved = actualSaved?.toApiDecimal(),
        createdAt = createdAt,
        resolvedAt = resolvedAt,
    )
}

private fun RiskClusterDTO.toDomain(): RiskCluster {
    val cat = ExpenseCategory.fromRawValue(category) ?: ExpenseCategory.OTHER
    return RiskCluster(
        day = day,
        category = cat,
        hour = hour,
        transactionCount = transactionCount,
        totalSpent = totalSpent.toApiDecimal(),
        averageSpent = averageSpent.toApiDecimal(),
        vulnerabilityScore = vulnerabilityScore,
    )
}

private fun NudgeDashboardDTO.toDomain(): NudgeDashboard = NudgeDashboard(
    goal = goal?.toDomain(),
    stats = NudgeStats(
        totalNudges = stats.totalNudges,
        pendingCount = stats.pendingCount,
        avoidedCount = stats.avoidedCount,
        spentCount = stats.spentCount,
        dismissedCount = stats.dismissedCount,
        avoidanceRatePct = stats.avoidanceRatePct,
        rescuedCashTotal = stats.rescuedCashTotal.toApiDecimal(),
        currency = stats.currency,
    ),
    recentNudges = recentNudges.map { it.toDomain() },
)

private fun NudgePredictionDTO.toDomain(): NudgePrediction {
    val cat = ExpenseCategory.fromRawValue(criticalCategory) ?: ExpenseCategory.OTHER
    return NudgePrediction(
        loggedNudgeId = loggedNudgeId,
        calculatedAt = calculatedAt,
        currency = currency,
        analyzedExpensesCount = analyzedExpensesCount,
        criticalDay = criticalDay,
        criticalCategory = cat,
        averageCriticalHour = averageCriticalHour,
        vulnerabilityScore = vulnerabilityScore,
        estimatedSavings = estimatedSavings.toApiDecimal(),
        triggerTime = NudgeTriggerTime(
            day = triggerTime.day,
            hour = triggerTime.hour,
            minute = triggerTime.minute,
        ),
        suggestedMessage = suggestedMessage,
        topClusters = topClusters.map { it.toDomain() },
        missingRates = missingRates,
    )
}

private fun ResolveNudgeInput.toDto(): ResolveNudgeRequest = ResolveNudgeRequest(
    outcome = outcome.rawValue,
    actualSaved = actualSaved?.toDouble(),
)

private fun ApiPricingUnit.toDomain(): PricingUnit = when (this) {
    ApiPricingUnit.unit -> PricingUnit.UNIT
    ApiPricingUnit.kg -> PricingUnit.KG
    ApiPricingUnit.g -> PricingUnit.G
    ApiPricingUnit.lb -> PricingUnit.LB
    ApiPricingUnit.oz -> PricingUnit.OZ
}

private fun PricingUnit.toDto(): ApiPricingUnit = when (this) {
    PricingUnit.UNIT -> ApiPricingUnit.unit
    PricingUnit.KG -> ApiPricingUnit.kg
    PricingUnit.G -> ApiPricingUnit.g
    PricingUnit.LB -> ApiPricingUnit.lb
    PricingUnit.OZ -> ApiPricingUnit.oz
}

private fun ApiShoppingListStatus.toDomain(): ShoppingListStatus = when (this) {
    ApiShoppingListStatus.`open` -> ShoppingListStatus.OPEN
    ApiShoppingListStatus.completed -> ShoppingListStatus.COMPLETED
}

private fun StoreDTO.toDomain(): Store = Store(
    id = id,
    name = name,
    address = address,
    latitude = latitude,
    longitude = longitude,
    createdAt = createdAt,
    updatedAt = updatedAt,
)

private fun StoreInput.toDto(): StoreRequest = StoreRequest(
    name = name,
    address = address,
    latitude = latitude,
    longitude = longitude,
)

private fun ProductDTO.toDomain(): Product = Product(
    id = id,
    name = name,
    brand = brand,
    presentation = presentation,
    defaultUnit = defaultUnit.toDomain(),
    createdAt = createdAt,
    updatedAt = updatedAt,
)

private fun ProductInput.toDto(): ProductRequest = ProductRequest(
    defaultUnit = defaultUnit.toDto(),
    name = name,
    brand = brand,
    presentation = presentation,
)

private fun ShoppingListItemDTO.toDomain(): ShoppingListItem = ShoppingListItem(
    id = id,
    shoppingListId = shoppingListId,
    product = product.toDomain(),
    unit = unit.toDomain(),
    quantity = quantity.toApiDecimal(),
    unitPrice = unitPrice?.toApiDecimal(),
    totalPrice = totalPrice?.toApiDecimal(),
    purchased = purchased,
    notes = notes,
    position = position,
    createdAt = createdAt,
    updatedAt = updatedAt,
)

private fun CreateShoppingItemInput.toDto(): CreateShoppingItemRequest = CreateShoppingItemRequest(
    productId = productId,
    quantity = quantity.toDouble(),
    notes = notes,
    purchased = purchased,
    totalPrice = totalPrice?.toDouble(),
    unit = unit?.toDto(),
    unitPrice = unitPrice?.toDouble(),
)

private fun UpdateShoppingItemInput.toDto(): UpdateShoppingItemRequest = UpdateShoppingItemRequest(
    purchased = purchased,
    quantity = quantity.toDouble(),
    unit = unit.toDto(),
    notes = notes,
    totalPrice = totalPrice?.toDouble(),
    unitPrice = unitPrice?.toDouble(),
)

private fun ShoppingListSummaryDTO.toDomain(): ShoppingListSummary {
    val cat = ExpenseCategory.fromRawValue(category) ?: ExpenseCategory.GROCERIES
    return ShoppingListSummary(
        id = id,
        store = store.toDomain(),
        title = title,
        shoppingDate = shoppingDate,
        currency = currency,
        category = cat,
        status = status.toDomain(),
        expenseId = expenseId,
        itemCount = itemCount,
        purchasedCount = purchasedCount,
        totalAmount = totalAmount.toApiDecimal(),
        createdAt = createdAt,
        updatedAt = updatedAt,
        completedAt = completedAt,
    )
}

private fun ShoppingListDetailDTO.toDomain(): ShoppingListDetail {
    val cat = ExpenseCategory.fromRawValue(category) ?: ExpenseCategory.GROCERIES
    return ShoppingListDetail(
        id = id,
        store = store.toDomain(),
        title = title,
        shoppingDate = shoppingDate,
        currency = currency,
        category = cat,
        status = status.toDomain(),
        expenseId = expenseId,
        notes = notes,
        itemCount = itemCount,
        purchasedCount = purchasedCount,
        totalAmount = totalAmount.toApiDecimal(),
        items = items.map { it.toDomain() },
        createdAt = createdAt,
        updatedAt = updatedAt,
        completedAt = completedAt,
    )
}

private fun CreateShoppingListInput.toDto(): CreateShoppingListRequest = CreateShoppingListRequest(
    currency = currency,
    shoppingDate = shoppingDate,
    storeId = storeId,
    category = category.rawValue,
    items = items.map { it.toDto() },
    notes = notes,
    title = title,
)

private fun UpdateShoppingListInput.toDto(): UpdateShoppingListRequest = UpdateShoppingListRequest(
    category = category.rawValue,
    currency = currency,
    shoppingDate = shoppingDate,
    storeId = storeId,
    notes = notes,
    title = title,
)

private fun PriceObservationDTO.toDomain(): PriceObservation = PriceObservation(
    shoppingListId = shoppingListId,
    date = date,
    unit = unit.toDomain(),
    quantity = quantity.toApiDecimal(),
    unitPrice = unitPrice.toApiDecimal(),
    totalPrice = totalPrice.toApiDecimal(),
    currency = currency,
    normalizedUnitPrice = normalizedUnitPrice.toApiDecimal(),
)

private fun StorePriceSummaryDTO.toDomain(): StorePriceSummary = StorePriceSummary(
    store = store.toDomain(),
    latestNormalizedPrice = latestNormalizedPrice.toApiDecimal(),
    minNormalizedPrice = minNormalizedPrice.toApiDecimal(),
    avgNormalizedPrice = avgNormalizedPrice.toApiDecimal(),
    observationCount = observationCount,
    lastPurchasedAt = lastPurchasedAt,
    latestUnit = latestUnit.toDomain(),
    latestUnitPrice = latestUnitPrice.toApiDecimal(),
    latestCurrency = latestCurrency,
    observations = observations.map { it.toDomain() },
)

private fun ProductPriceComparisonDTO.toDomain(): ProductPriceComparison = ProductPriceComparison(
    product = product.toDomain(),
    currency = currency,
    normalizedUnit = normalizedUnit,
    cheapestStoreId = cheapestStoreId,
    stores = stores.map { it.toDomain() },
    missingRates = missingRates,
    fx = FxInfo(asOf = fx.asOf, source = fx.source),
)
