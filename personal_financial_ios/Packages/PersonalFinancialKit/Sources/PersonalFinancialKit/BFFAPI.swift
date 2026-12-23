import Foundation
import WanakaAPI

/// The backend operations the app uses, in the app's own models — a thin layer over the
/// generated client (`client.api`, target WanakaAPI). Same contracts as the React app
/// (`src/features/*/api.ts`), relative to the API root (e.g. `…:4000/api`).
///
/// (Named after the retired wanaka_bff; the backend is now wanaka_personal_financial.)
public struct BFFAPI: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    // MARK: Auth (cookie session)

    /// POST /auth/login → 200 { user } + `wanaka_session` cookie.
    public func login(_ credentials: LoginCredentials) async throws -> User {
        do {
            let response = try await client.call {
                try await $0.login(body: .json(.init(
                    password: credentials.password,
                    rememberMe: credentials.rememberMe,
                    username: credentials.username
                ))).ok.body.json
            }
            return response.user.toUser()
        } catch let error as APIError {
            if error.status == 401 {
                throw APIError(status: 401, code: error.code, message: "Incorrect username or password")
            }
            if error.status == nil || (error.status ?? 0) >= 500 {
                throw APIError(status: error.status, code: error.code,
                               message: "The sign-in service is unavailable right now. Please try again in a moment.")
            }
            throw error
        }
    }

    /// GET /auth/me → the session user, or nil when signed out (401).
    public func currentUser() async throws -> User? {
        do {
            return try await client.call { try await $0.me().ok.body.json }.user.toUser()
        } catch let error as APIError where error.isUnauthorized {
            return nil
        }
    }

    /// GET /auth/config → public registration mode and email verification policy.
    public func authConfig() async throws -> AuthConfig {
        let dto = try await client.call { try await $0.authConfig().ok.body.json }
        let mode = RegistrationMode(rawValue: dto.registrationMode.rawValue) ?? .invite
        return AuthConfig(registrationMode: mode, emailVerificationRequired: dto.emailVerificationRequired)
    }

    /// POST /auth/register → 201 RegisterResult (+ optional session cookie when signedIn).
    public func register(_ input: RegisterInput) async throws -> RegisterResult {
        let trimmedInvite = input.inviteCode?.trimmingCharacters(in: .whitespacesAndNewlines)
        let dto = try await client.call {
            try await $0.register(body: .json(.init(
                email: input.email,
                inviteCode: (trimmedInvite?.isEmpty ?? true) ? nil : trimmedInvite,
                password: input.password,
                rememberMe: input.rememberMe
            ))).created.body.json
        }
        return RegisterResult(
            user: dto.user.toUser(),
            emailVerificationRequired: dto.emailVerificationRequired,
            signedIn: dto.signedIn
        )
    }

    /// POST /auth/verify-email → 200 { ok: true }.
    public func verifyEmail(token: String) async throws {
        _ = try await client.call { try await $0.verifyEmail(body: .json(.init(token: token))).ok }
    }

    /// POST /auth/resend-verification → 200 { ok: true }.
    public func resendVerification() async throws {
        _ = try await client.call { try await $0.resendVerification().ok }
    }

    /// POST /auth/forgot-password → 200 { ok: true }.
    public func forgotPassword(email: String) async throws {
        _ = try await client.call { try await $0.forgotPassword(body: .json(.init(email: email))).ok }
    }

    /// POST /auth/reset-password → 200 { ok: true }.
    public func resetPassword(token: String, newPassword: String) async throws {
        _ = try await client.call {
            try await $0.resetPassword(body: .json(.init(newPassword: newPassword, token: token))).ok
        }
    }

    /// POST /auth/change-password → 200 { ok: true } (revokes all sessions).
    public func changePassword(currentPassword: String, newPassword: String) async throws {
        _ = try await client.call {
            try await $0.changePassword(body: .json(.init(
                currentPassword: currentPassword,
                newPassword: newPassword
            ))).ok
        }
    }

    /// POST /auth/logout (clears the cookie server-side).
    public func logout() async throws {
        _ = try await client.call { try await $0.logout().ok }
    }

    /// POST /auth/logout-all (revokes every active session for the user).
    public func logoutAll() async throws {
        _ = try await client.call { try await $0.logoutAll().ok }
    }

    /// GET /account/export → portable JSON archive of all user-owned records (GDPR Art. 20).
    public func exportAccountData() async throws -> AccountExportFile {
        let ok = try await client.call { try await $0.exportAccount().ok }
        let payload = try ok.body.json
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(payload)
        let filename = Self.parseExportFilename(from: ok.headers.contentDisposition)
            ?? "wanaka-account-export-\(CalendarDay.today()).json"
        return AccountExportFile(data: data, filename: filename)
    }

    private static func parseExportFilename(from disposition: String?) -> String? {
        guard let disposition,
              let range = disposition.range(of: #"filename="?([^";]+)"?"#, options: .regularExpression)
        else { return nil }
        let match = String(disposition[range])
            .replacingOccurrences(of: "filename=", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
        return match.isEmpty ? nil : match
    }

    /// Two-step password-confirmed account deletion (POST /account/delete-confirmation + DELETE /account).
    public func deleteAccount(password: String) async throws {
        let confirmation = try await client.call {
            try await $0.requestDeleteConfirmation(body: .json(.init(password: password))).ok.body.json
        }
        _ = try await client.call {
            try await $0.deleteAccount(headers: .init(xDeleteConfirmation: confirmation.confirmationToken)).ok
        }
    }

    // MARK: Profile

    /// GET /profile → nil when the user has no profile yet (404).
    public func profile() async throws -> Profile? {
        do {
            let dto = try await client.call { try await $0.getProfile().ok.body.json }
            return Profile(dto: dto)
        } catch let error as APIError where error.status == 404 {
            return nil
        }
    }

    /// POST /profile → 204.
    public func createProfile(_ profile: Profile) async throws {
        _ = try await client.call { try await $0.createProfile(body: .json(profile.dto)).noContent }
    }

    /// PUT /profile → 204.
    public func updateProfile(_ profile: Profile) async throws {
        _ = try await client.call { try await $0.updateProfile(body: .json(profile.dto)).noContent }
    }

    // MARK: Net Worth

    /// GET /net-worth?currency=
    public func netWorth(currency: String) async throws -> NetWorthSummary {
        let dto = try await client.call { try await $0.getNetWorth(query: .init(currency: currency)).ok.body.json }
        return try NetWorthSummary(dto: dto)
    }

    // MARK: Assets & Valuations

    /// GET /assets(?kind=)
    public func assets(kind: AssetKind? = nil) async throws -> [Asset] {
        let queryKind = kind.map { Operations.ListAssets.Input.Query.KindPayload(rawValue: $0.rawValue)! }
        let dtos = try await client.call { try await $0.listAssets(query: .init(kind: queryKind)).ok.body.json }
        return try dtos.map(Asset.init(dto:))
    }

    /// GET /assets/{id}
    public func asset(id: String) async throws -> Asset {
        try Asset(dto: try await client.call { try await $0.getAsset(path: .init(id: id)).ok.body.json })
    }

    /// POST /assets → 201.
    public func createAsset(_ input: CreateAssetInput) async throws -> Asset {
        try Asset(dto: try await client.call { try await $0.createAsset(body: .json(input.dto)).created.body.json })
    }

    /// PUT /assets/{id} → 200 (replaces every field, so nil notes clears it).
    public func updateAsset(id: String, _ input: UpdateAssetInput) async throws -> Asset {
        try Asset(dto: try await client.call {
            try await $0.updateAsset(path: .init(id: id), body: .json(input.dto)).ok.body.json
        })
    }

    /// DELETE /assets/{id} → 204.
    public func deleteAsset(id: String) async throws {
        _ = try await client.call { try await $0.deleteAsset(path: .init(id: id)).noContent }
    }

    /// GET /assets/{id}/valuations → newest valuedAt first.
    public func valuations(assetId: String) async throws -> [Valuation] {
        let dtos = try await client.call { try await $0.listValuations(path: .init(id: assetId)).ok.body.json }
        return dtos.map(Valuation.init(dto:))
    }

    /// POST /assets/{id}/valuations → 201.
    public func addValuation(assetId: String, _ input: CreateValuationInput) async throws -> Valuation {
        Valuation(dto: try await client.call {
            try await $0.createValuation(path: .init(id: assetId), body: .json(input.dto)).created.body.json
        })
    }

    /// PUT /assets/{id}/valuations/{valuationId} → 200.
    public func updateValuation(assetId: String, valuationId: String, _ input: CreateValuationInput) async throws -> Valuation {
        Valuation(dto: try await client.call {
            try await $0.updateValuation(
                path: .init(id: assetId, valuationId: valuationId),
                body: .json(input.dto)
            ).ok.body.json
        })
    }

    /// DELETE /assets/{id}/valuations/{valuationId} → 204.
    public func deleteValuation(assetId: String, valuationId: String) async throws {
        _ = try await client.call {
            try await $0.deleteValuation(path: .init(id: assetId, valuationId: valuationId)).noContent
        }
    }

    // MARK: Equity Insights

    /// GET /equities/analyze/{ticker}?ai=true|false → technical indicators + optional AI narrative.
    public func analyzeEquity(ticker: String, ai: Bool = true) async throws -> EquityInsight {
        let normalized = ticker.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let dto = try await client.call {
            try await $0.analyzeEquity(path: .init(ticker: normalized), query: .init(ai: ai)).ok.body.json
        }
        return EquityInsight(dto: dto)
    }

    /// GET /equities/analyze/batch/default?ai=true|false → insights for all owned equity holdings.
    public func analyzeDefaultEquities(ai: Bool = false) async throws -> [EquityInsight] {
        let dtos = try await client.call {
            try await $0.analyzeDefaultEquities(query: .init(ai: ai)).ok.body.json
        }
        return dtos.map(EquityInsight.init(dto:))
    }

    // MARK: Investor Profile

    /// GET /investor-profile → nil when the user has not completed an assessment yet (404).
    public func investorProfile() async throws -> InvestorProfile? {
        do {
            let dto = try await client.call { try await $0.getInvestorProfile().ok.body.json }
            return InvestorProfile(dto: dto)
        } catch let error as APIError where error.status == 404 {
            return nil
        }
    }

    /// PUT /investor-profile → 200.
    public func assessInvestorProfile(_ input: AssessmentInput) async throws -> InvestorProfile {
        let dto = try await client.call { try await $0.assessInvestorProfile(body: .json(input.dto)).ok.body.json }
        return InvestorProfile(dto: dto)
    }

    // MARK: Expenses

    /// GET /expenses?from=&to= (inclusive), newest date first.
    public func expenses(from: String, to: String) async throws -> [Expense] {
        let dtos = try await client.call { try await $0.listExpenses(query: .init(from: from, to: to)).ok.body.json }
        return try dtos.map(Expense.init(dto:))
    }

    /// POST /expenses → 201.
    public func createExpense(_ input: ExpenseInput) async throws -> Expense {
        try Expense(dto: try await client.call { try await $0.createExpense(body: .json(input.dto)).created.body.json })
    }

    /// PUT /expenses/{id}: replaces every field, so a nil description clears it.
    public func updateExpense(id: String, _ input: ExpenseInput) async throws -> Expense {
        try Expense(dto: try await client.call {
            try await $0.updateExpense(path: .init(id: id), body: .json(input.dto)).ok.body.json
        })
    }

    public func deleteExpense(id: String) async throws {
        _ = try await client.call { try await $0.deleteExpense(path: .init(id: id)).noContent }
    }

    // MARK: Behavioral Nudges

    /// GET /nudges → dashboard with North Star goal, stats, and recent nudges.
    public func nudgeDashboard() async throws -> NudgeDashboard {
        let dto = try await client.call { try await $0.getNudgeDashboard().ok.body.json }
        return try NudgeDashboard(dto: dto)
    }

    /// PUT /nudges/goal → create or update the North Star savings goal and monitored categories.
    public func saveNudgeGoal(_ input: UpsertNudgeGoalInput) async throws -> NudgeGoal {
        let dto = try await client.call {
            try await $0.upsertNudgeGoal(body: .json(input.dto)).ok.body.json
        }
        return NudgeGoal(dto: dto)
    }

    /// POST /nudges/analyze?tzOffsetMinutes=&lookbackDays=
    public func analyzeNudges(tzOffsetMinutes: Int, lookbackDays: Int? = nil) async throws -> NudgePrediction {
        let dto = try await client.call {
            try await $0.analyzeNudges(query: .init(tzOffsetMinutes: tzOffsetMinutes, lookbackDays: lookbackDays)).ok.body.json
        }
        return try NudgePrediction(dto: dto)
    }

    /// GET /nudges/history?limit=
    public func nudgeHistory(limit: Int? = nil) async throws -> [NudgeLog] {
        let dtos = try await client.call {
            try await $0.listNudgeHistory(query: .init(limit: limit)).ok.body.json
        }
        return try dtos.map(NudgeLog.init(dto:))
    }

    /// POST /nudges/{id}/resolve
    public func resolveNudge(id: String, _ input: ResolveNudgeInput) async throws -> NudgeLog {
        let dto = try await client.call {
            try await $0.resolveNudge(path: .init(id: id), body: .json(input.dto)).ok.body.json
        }
        return try NudgeLog(dto: dto)
    }

    // MARK: Preferences and FX

    public func preferences() async throws -> Preferences {
        let dto = try await client.call { try await $0.getPreferences().ok.body.json }
        return Preferences(
            baseCurrency: dto.baseCurrency,
            equityAiProvider: EquityAIProvider.fromWire(dto.equityAiProvider),
            equityAiModel: dto.equityAiModel
        )
    }

    public func updatePreferences(_ preferences: Preferences) async throws -> Preferences {
        let saved = try await client.call {
            try await $0.putPreferences(
                body: .json(
                    .init(
                        baseCurrency: preferences.baseCurrency,
                        equityAiModel: preferences.equityAiModel ?? "",
                        equityAiProvider: preferences.equityAiProvider.rawValue
                    )
                )
            ).ok.body.json
        }
        return Preferences(
            baseCurrency: saved.baseCurrency,
            equityAiProvider: EquityAIProvider.fromWire(saved.equityAiProvider),
            equityAiModel: saved.equityAiModel
        )
    }

    /// GET /fx/rates?base= (live cached exchange rates re-based by the backend).
    public func fxRates(base: String) async throws -> FxRates {
        let dto = try await client.call { try await $0.getFxRates(query: .init(base: base)).ok.body.json }
        return FxRates(base: dto.base, asOf: dto.asOf, source: dto.source, rates: dto.rates.additionalProperties)
    }

    // MARK: Stores

    public func stores() async throws -> [Store] {
        let dtos = try await client.call { try await $0.listStores().ok.body.json }
        return dtos.map(Store.init(dto:))
    }

    public func createStore(_ input: StoreInput) async throws -> Store {
        Store(dto: try await client.call { try await $0.createStore(body: .json(input.dto)).created.body.json })
    }

    public func updateStore(id: String, _ input: StoreInput) async throws -> Store {
        Store(dto: try await client.call {
            try await $0.updateStore(path: .init(id: id), body: .json(input.dto)).ok.body.json
        })
    }

    public func deleteStore(id: String) async throws {
        _ = try await client.call { try await $0.deleteStore(path: .init(id: id)).noContent }
    }

    // MARK: Products & Price Comparison

    public func products(query: String? = nil) async throws -> [Product] {
        let trimmed = query?.trimmingCharacters(in: .whitespacesAndNewlines)
        let q = (trimmed?.isEmpty ?? true) ? nil : trimmed
        let dtos = try await client.call { try await $0.listProducts(query: .init(q: q)).ok.body.json }
        return dtos.map(Product.init(dto:))
    }

    public func createProduct(_ input: ProductInput) async throws -> Product {
        Product(dto: try await client.call { try await $0.createProduct(body: .json(input.dto)).created.body.json })
    }

    public func updateProduct(id: String, _ input: ProductInput) async throws -> Product {
        Product(dto: try await client.call {
            try await $0.updateProduct(path: .init(id: id), body: .json(input.dto)).ok.body.json
        })
    }

    public func deleteProduct(id: String) async throws {
        _ = try await client.call { try await $0.deleteProduct(path: .init(id: id)).noContent }
    }

    public func productPrices(id: String, currency: String) async throws -> ProductPriceComparison {
        let dto = try await client.call {
            try await $0.getProductPrices(path: .init(id: id), query: .init(currency: currency)).ok.body.json
        }
        return ProductPriceComparison(dto: dto)
    }

    // MARK: Shopping Lists & Items

    public func shoppingLists(
        status: ShoppingListStatus? = nil,
        storeId: String? = nil,
        from: String? = nil,
        to: String? = nil
    ) async throws -> [ShoppingListSummary] {
        let statusQuery = status.flatMap { Operations.ListShoppingLists.Input.Query.StatusPayload(rawValue: $0.rawValue) }
        let dtos = try await client.call {
            try await $0.listShoppingLists(query: .init(status: statusQuery, storeId: storeId, from: from, to: to)).ok.body.json
        }
        return try dtos.map(ShoppingListSummary.init(dto:))
    }

    public func shoppingList(id: String) async throws -> ShoppingListDetail {
        try ShoppingListDetail(dto: try await client.call {
            try await $0.getShoppingList(path: .init(id: id)).ok.body.json
        })
    }

    public func createShoppingList(_ input: CreateShoppingListInput) async throws -> ShoppingListDetail {
        try ShoppingListDetail(dto: try await client.call {
            try await $0.createShoppingList(body: .json(input.dto)).created.body.json
        })
    }

    public func updateShoppingList(id: String, _ input: UpdateShoppingListInput) async throws -> ShoppingListDetail {
        try ShoppingListDetail(dto: try await client.call {
            try await $0.updateShoppingList(path: .init(id: id), body: .json(input.dto)).ok.body.json
        })
    }

    public func deleteShoppingList(id: String, deleteExpense: Bool = false) async throws {
        _ = try await client.call {
            try await $0.deleteShoppingList(path: .init(id: id), query: .init(deleteExpense: deleteExpense)).noContent
        }
    }

    public func completeShoppingList(id: String) async throws -> ShoppingListDetail {
        try ShoppingListDetail(dto: try await client.call {
            try await $0.completeShoppingList(path: .init(id: id)).ok.body.json
        })
    }

    public func reopenShoppingList(id: String) async throws -> ShoppingListDetail {
        try ShoppingListDetail(dto: try await client.call {
            try await $0.reopenShoppingList(path: .init(id: id)).ok.body.json
        })
    }

    public func duplicateShoppingList(id: String) async throws -> ShoppingListDetail {
        try ShoppingListDetail(dto: try await client.call {
            try await $0.duplicateShoppingList(path: .init(id: id)).created.body.json
        })
    }

    public func addShoppingItem(listId: String, _ input: CreateShoppingItemInput) async throws -> ShoppingListItem {
        ShoppingListItem(dto: try await client.call {
            try await $0.createShoppingItem(path: .init(id: listId), body: .json(input.dto)).created.body.json
        })
    }

    public func updateShoppingItem(
        listId: String,
        itemId: String,
        _ input: UpdateShoppingItemInput
    ) async throws -> ShoppingListItem {
        ShoppingListItem(dto: try await client.call {
            try await $0.updateShoppingItem(path: .init(id: listId, itemId: itemId), body: .json(input.dto)).ok.body.json
        })
    }

    public func deleteShoppingItem(listId: String, itemId: String) async throws {
        _ = try await client.call {
            try await $0.deleteShoppingItem(path: .init(id: listId, itemId: itemId)).noContent
        }
    }

    // MARK: Shared Shopping Lists (owner share management & public guest access)

    public func shareShoppingList(id: String) async throws -> ShoppingListShareInfo {
        let data = try await client.requestData(method: "POST", path: "shopping-lists/\(id)/share")
        do {
            return try JSONDecoder().decode(ShoppingListShareInfo.self, from: data)
        } catch {
            throw APIError.decoding
        }
    }

    public func revokeShoppingListShare(id: String) async throws {
        _ = try await client.requestData(method: "DELETE", path: "shopping-lists/\(id)/share")
    }

    public func sharedShoppingList(token: String) async throws -> SharedShoppingList {
        let data = try await client.requestData(method: "GET", path: "shared/shopping-lists/\(token)")
        do {
            return try JSONDecoder().decode(SharedShoppingList.self, from: data)
        } catch {
            throw APIError.decoding
        }
    }

    /// Restricted recipient update: ONLY `purchased`, `unitPrice`, and `totalPrice` may be sent.
    /// Pass `.some(nil)` to explicitly clear a price, or `nil` (outer optional) to leave it unchanged.
    public func updateSharedShoppingItem(
        token: String,
        itemId: String,
        purchased: Bool? = nil,
        unitPrice: Decimal?? = nil,
        totalPrice: Decimal?? = nil
    ) async throws -> SharedShoppingItem {
        var payload: [String: Any] = [:]
        if let purchased { payload["purchased"] = purchased }
        if let unitPrice {
            payload["unitPrice"] = unitPrice.map { NSDecimalNumber(decimal: $0) } ?? NSNull()
        }
        if let totalPrice {
            payload["totalPrice"] = totalPrice.map { NSDecimalNumber(decimal: $0) } ?? NSNull()
        }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let data = try await client.requestData(
            method: "PATCH",
            path: "shared/shopping-lists/\(token)/items/\(itemId)",
            body: body
        )
        do {
            return try JSONDecoder().decode(SharedShoppingItem.self, from: data)
        } catch {
            throw APIError.decoding
        }
    }
}

// MARK: - Mapping generated types ↔ app models

extension Components.Schemas.UserDTO {
    /// Same mapping as the React app's `toUser()`: the backend knows `{ id, username }`;
    /// email = username when it contains "@", name = username or the part before "@".
    func toUser() -> User {
        let isEmail = username.contains("@")
        let handle = isEmail ? String(username.split(separator: "@").first ?? "") : username
        return User(id: id, email: isEmail ? username : "", name: handle.isEmpty ? "User" : handle, emailVerified: emailVerified)
    }
}

extension Expense {
    init(dto: Components.Schemas.ExpenseDTO) throws {
        guard let category = ExpenseCategory(rawValue: dto.category) else { throw APIError.decoding }
        self.init(
            id: dto.id,
            date: dto.date,
            spentTime: dto.spentTime,
            amount: Decimal(apiNumber: dto.amount),
            currency: dto.currency,
            category: category,
            description: dto.description,
            shoppingListId: dto.shoppingListId,
            createdAt: dto.createdAt,
            updatedAt: dto.updatedAt
        )
    }
}

extension ExpenseInput {
    var dto: Components.Schemas.ExpenseRequest {
        .init(
            amount: amount.apiNumber,
            category: category.rawValue,
            currency: currency,
            date: date,
            description: description,
            spentTime: spentTime
        )
    }
}

extension Profile {
    init(dto: Components.Schemas.ProfileDTO) {
        self.init(
            firstname: dto.firstname,
            lastname: dto.lastname,
            email: dto.email,
            cellphone: dto.cellphone,
            phone: dto.phone,
            gender: dto.gender,
            address: dto.address,
            city: dto.city
        )
    }

    var dto: Components.Schemas.ProfileDTO {
        .init(
            address: address,
            cellphone: cellphone,
            city: city,
            email: email,
            firstname: firstname,
            gender: gender,
            lastname: lastname,
            phone: phone
        )
    }
}

extension AssetKind {
    init(dto: Components.Schemas.HoldingKind) {
        switch dto {
        case .asset: self = .asset
        case .liability: self = .liability
        }
    }

    var dto: Components.Schemas.HoldingKind {
        switch self {
        case .asset: .asset
        case .liability: .liability
        }
    }
}

extension Asset {
    init(dto: Components.Schemas.AssetDTO) throws {
        guard let category = AssetCategory(rawValue: dto.category) else { throw APIError.decoding }
        self.init(
            id: dto.id,
            kind: AssetKind(dto: dto.kind),
            name: dto.name,
            category: category,
            currency: dto.currency,
            notes: dto.notes,
            quantity: dto.quantity.map(Decimal.init(apiNumber:)),
            currentValue: Decimal(apiNumber: dto.currentValue),
            currentValueDate: dto.currentValueDate,
            previousValue: dto.previousValue.map(Decimal.init(apiNumber:)),
            createdAt: dto.createdAt,
            updatedAt: dto.updatedAt
        )
    }
}

extension CreateAssetInput {
    var dto: Components.Schemas.CreateAssetRequest {
        .init(
            category: category.rawValue,
            currency: currency,
            kind: kind.dto,
            name: name,
            notes: notes,
            quantity: quantity?.apiNumber,
            value: value.apiNumber,
            valuedAt: valuedAt
        )
    }
}

extension UpdateAssetInput {
    var dto: Components.Schemas.UpdateAssetRequest {
        .init(
            category: category.rawValue,
            name: name,
            notes: notes,
            quantity: quantity?.apiNumber
        )
    }
}

extension Valuation {
    init(dto: Components.Schemas.ValuationDTO) {
        self.init(
            id: dto.id,
            assetId: dto.assetId,
            value: Decimal(apiNumber: dto.value),
            valuedAt: dto.valuedAt,
            note: dto.note,
            createdAt: dto.createdAt
        )
    }
}

extension CreateValuationInput {
    var dto: Components.Schemas.ValuationRequest {
        .init(
            note: note,
            value: value.apiNumber,
            valuedAt: valuedAt
        )
    }
}

extension NetWorthSummary {
    init(dto: Components.Schemas.NetWorthSummary) throws {
        let categories = try dto.byCategory.map { row -> CategoryTotal in
            guard let category = AssetCategory(rawValue: row.category) else { throw APIError.decoding }
            return CategoryTotal(
                kind: AssetKind(dto: row.kind),
                category: category,
                value: Decimal(apiNumber: row.value),
                count: row.count
            )
        }
        let points = dto.history.map {
            NetWorthPoint(
                date: $0.date,
                assets: Decimal(apiNumber: $0.assets),
                liabilities: Decimal(apiNumber: $0.liabilities),
                expenses: Decimal(apiNumber: $0.expenses),
                netWorth: Decimal(apiNumber: $0.netWorth)
            )
        }
        self.init(
            currency: dto.currency,
            asOf: dto.asOf,
            totalAssets: Decimal(apiNumber: dto.totalAssets),
            totalLiabilities: Decimal(apiNumber: dto.totalLiabilities),
            totalExpenses: Decimal(apiNumber: dto.totalExpenses),
            netWorth: Decimal(apiNumber: dto.netWorth),
            assetCount: dto.assetCount,
            liabilityCount: dto.liabilityCount,
            expenseCount: dto.expenseCount,
            byCategory: categories,
            history: points,
            missingRates: dto.missingRates,
            fx: FxInfo(asOf: dto.fx.asOf, source: dto.fx.source)
        )
    }
}

extension InvestorProfile {
    init(dto: Components.Schemas.InvestorProfileDTO) {
        self.init(
            capacity: FinancialCapacity(
                timeHorizonYears: dto.capacity.timeHorizonYears,
                emergencyFundMonths: dto.capacity.emergencyFundMonths,
                investableAmount: Decimal(apiNumber: dto.capacity.investableAmount),
                monthlyContribution: Decimal(apiNumber: dto.capacity.monthlyContribution),
                currency: dto.capacity.currency
            ),
            tolerance: RiskTolerance(
                experienceLevel: ExperienceLevel(dto: dto.tolerance.experienceLevel),
                maxAcceptableLossPct: dto.tolerance.maxAcceptableLossPct,
                marketDropReaction: MarketDropReaction(dto: dto.tolerance.marketDropReaction),
                esgPreference: dto.tolerance.esgPreference
            ),
            capacityScore: dto.capacityScore,
            toleranceScore: dto.toleranceScore,
            riskScore: dto.riskScore,
            riskTier: RiskTier(dto: dto.riskTier),
            targetAllocation: AllocationTarget(
                equitiesPct: dto.targetAllocation.equitiesPct,
                fixedIncomePct: dto.targetAllocation.fixedIncomePct,
                alternativesPct: dto.targetAllocation.alternativesPct,
                cashPct: dto.targetAllocation.cashPct
            ),
            createdAt: dto.createdAt,
            updatedAt: dto.updatedAt,
            reviewDueAt: dto.reviewDueAt,
            reviewRequired: dto.reviewRequired
        )
    }
}

extension AssessmentInput {
    var dto: Components.Schemas.AssessmentRequest {
        .init(
            capacity: .init(
                currency: capacity.currency,
                emergencyFundMonths: capacity.emergencyFundMonths,
                investableAmount: capacity.investableAmount.apiNumber,
                monthlyContribution: capacity.monthlyContribution.apiNumber,
                timeHorizonYears: capacity.timeHorizonYears
            ),
            tolerance: .init(
                esgPreference: tolerance.esgPreference,
                experienceLevel: tolerance.experienceLevel.dto,
                marketDropReaction: tolerance.marketDropReaction.dto,
                maxAcceptableLossPct: tolerance.maxAcceptableLossPct
            )
        )
    }
}

extension ExperienceLevel {
    init(dto: Components.Schemas.ExperienceLevel) {
        switch dto {
        case .beginner: self = .beginner
        case .intermediate: self = .intermediate
        case .advanced: self = .advanced
        }
    }

    var dto: Components.Schemas.ExperienceLevel {
        switch self {
        case .beginner: .beginner
        case .intermediate: .intermediate
        case .advanced: .advanced
        }
    }
}

extension MarketDropReaction {
    init(dto: Components.Schemas.MarketDropReaction) {
        switch dto {
        case .sellEverything: self = .sellEverything
        case .sellSome: self = .sellSome
        case .hold: self = .hold
        case .buyMore: self = .buyMore
        }
    }

    var dto: Components.Schemas.MarketDropReaction {
        switch self {
        case .sellEverything: .sellEverything
        case .sellSome: .sellSome
        case .hold: .hold
        case .buyMore: .buyMore
        }
    }
}

extension RiskTier {
    init(dto: Components.Schemas.RiskTier) {
        switch dto {
        case .conservative: self = .conservative
        case .moderate: self = .moderate
        case .balanced: self = .balanced
        case .growth: self = .growth
        case .aggressive: self = .aggressive
        }
    }
}

extension PricingUnit {
    init(dto: Components.Schemas.PricingUnit) {
        switch dto {
        case .unit: self = .unit
        case .kg: self = .kg
        case .g: self = .g
        case .lb: self = .lb
        case .oz: self = .oz
        }
    }

    var dto: Components.Schemas.PricingUnit {
        switch self {
        case .unit: .unit
        case .kg: .kg
        case .g: .g
        case .lb: .lb
        case .oz: .oz
        }
    }
}

extension ShoppingListStatus {
    init(dto: Components.Schemas.ShoppingListStatus) {
        switch dto {
        case .open: self = .open
        case .completed: self = .completed
        }
    }
}

extension Store {
    init(dto: Components.Schemas.StoreDTO) {
        self.init(
            id: dto.id,
            name: dto.name,
            address: dto.address,
            latitude: dto.latitude,
            longitude: dto.longitude,
            createdAt: dto.createdAt,
            updatedAt: dto.updatedAt
        )
    }
}

extension StoreInput {
    var dto: Components.Schemas.StoreRequest {
        .init(address: address, latitude: latitude, longitude: longitude, name: name)
    }
}

extension Product {
    init(dto: Components.Schemas.ProductDTO) {
        self.init(
            id: dto.id,
            name: dto.name,
            brand: dto.brand,
            presentation: dto.presentation,
            defaultUnit: PricingUnit(dto: dto.defaultUnit),
            createdAt: dto.createdAt,
            updatedAt: dto.updatedAt
        )
    }
}

extension ProductInput {
    var dto: Components.Schemas.ProductRequest {
        .init(brand: brand, defaultUnit: defaultUnit.dto, name: name, presentation: presentation)
    }
}

extension ShoppingListItem {
    init(dto: Components.Schemas.ShoppingListItemDTO) {
        self.init(
            id: dto.id,
            shoppingListId: dto.shoppingListId,
            product: Product(dto: dto.product),
            unit: PricingUnit(dto: dto.unit),
            quantity: Decimal(apiNumber: dto.quantity),
            unitPrice: dto.unitPrice.map(Decimal.init(apiNumber:)),
            totalPrice: dto.totalPrice.map(Decimal.init(apiNumber:)),
            purchased: dto.purchased,
            notes: dto.notes,
            position: dto.position,
            createdAt: dto.createdAt,
            updatedAt: dto.updatedAt
        )
    }
}

extension CreateShoppingItemInput {
    var dto: Components.Schemas.CreateShoppingItemRequest {
        .init(
            notes: notes,
            productId: productId,
            purchased: purchased,
            quantity: quantity.apiNumber,
            totalPrice: totalPrice?.apiNumber,
            unit: unit?.dto,
            unitPrice: unitPrice?.apiNumber
        )
    }
}

extension UpdateShoppingItemInput {
    var dto: Components.Schemas.UpdateShoppingItemRequest {
        .init(
            notes: notes,
            purchased: purchased,
            quantity: quantity.apiNumber,
            totalPrice: totalPrice?.apiNumber,
            unit: unit.dto,
            unitPrice: unitPrice?.apiNumber
        )
    }
}

extension ShoppingListSummary {
    init(dto: Components.Schemas.ShoppingListSummaryDTO) throws {
        guard let cat = ExpenseCategory(rawValue: dto.category) else { throw APIError.decoding }
        self.init(
            id: dto.id,
            store: Store(dto: dto.store),
            title: dto.title,
            shoppingDate: dto.shoppingDate,
            currency: dto.currency,
            category: cat,
            status: ShoppingListStatus(dto: dto.status),
            expenseId: dto.expenseId,
            itemCount: dto.itemCount,
            purchasedCount: dto.purchasedCount,
            totalAmount: Decimal(apiNumber: dto.totalAmount),
            createdAt: dto.createdAt,
            updatedAt: dto.updatedAt,
            completedAt: dto.completedAt
        )
    }
}

extension ShoppingListDetail {
    init(dto: Components.Schemas.ShoppingListDetailDTO) throws {
        guard let cat = ExpenseCategory(rawValue: dto.category) else { throw APIError.decoding }
        self.init(
            id: dto.id,
            store: Store(dto: dto.store),
            title: dto.title,
            shoppingDate: dto.shoppingDate,
            currency: dto.currency,
            category: cat,
            status: ShoppingListStatus(dto: dto.status),
            expenseId: dto.expenseId,
            notes: dto.notes,
            itemCount: dto.itemCount,
            purchasedCount: dto.purchasedCount,
            totalAmount: Decimal(apiNumber: dto.totalAmount),
            items: dto.items.map(ShoppingListItem.init(dto:)),
            createdAt: dto.createdAt,
            updatedAt: dto.updatedAt,
            completedAt: dto.completedAt
        )
    }
}

extension CreateShoppingListInput {
    var dto: Components.Schemas.CreateShoppingListRequest {
        .init(
            category: category.rawValue,
            currency: currency,
            items: items.isEmpty ? nil : items.map(\.dto),
            notes: notes,
            shoppingDate: shoppingDate,
            storeId: storeId,
            title: title
        )
    }
}

extension UpdateShoppingListInput {
    var dto: Components.Schemas.UpdateShoppingListRequest {
        .init(
            category: category.rawValue,
            currency: currency,
            notes: notes,
            shoppingDate: shoppingDate,
            storeId: storeId,
            title: title
        )
    }
}

extension ProductPriceComparison {
    init(dto: Components.Schemas.ProductPriceComparisonDTO) {
        self.init(
            product: Product(dto: dto.product),
            currency: dto.currency,
            normalizedUnit: dto.normalizedUnit,
            cheapestStoreId: dto.cheapestStoreId,
            stores: dto.stores.map { s in
                StorePriceSummary(
                    store: Store(dto: s.store),
                    latestNormalizedPrice: Decimal(apiNumber: s.latestNormalizedPrice),
                    minNormalizedPrice: Decimal(apiNumber: s.minNormalizedPrice),
                    avgNormalizedPrice: Decimal(apiNumber: s.avgNormalizedPrice),
                    observationCount: s.observationCount,
                    lastPurchasedAt: s.lastPurchasedAt,
                    latestUnit: PricingUnit(dto: s.latestUnit),
                    latestUnitPrice: Decimal(apiNumber: s.latestUnitPrice),
                    latestCurrency: s.latestCurrency,
                    observations: s.observations.map { o in
                        PriceObservation(
                            shoppingListId: o.shoppingListId,
                            date: o.date,
                            unit: PricingUnit(dto: o.unit),
                            quantity: Decimal(apiNumber: o.quantity),
                            unitPrice: Decimal(apiNumber: o.unitPrice),
                            totalPrice: Decimal(apiNumber: o.totalPrice),
                            currency: o.currency,
                            normalizedUnitPrice: Decimal(apiNumber: o.normalizedUnitPrice)
                        )
                    }
                )
            },
            missingRates: dto.missingRates,
            fx: FxInfo(asOf: dto.fx.asOf, source: dto.fx.source)
        )
    }
}

extension NudgeTriggerTime {
    init(dto: Components.Schemas.NudgeTriggerTime) {
        self.init(day: dto.day, hour: dto.hour, minute: dto.minute)
    }
}

extension RiskCluster {
    init(dto: Components.Schemas.RiskClusterDTO) throws {
        let cat = ExpenseCategory(rawValue: dto.category) ?? .other
        self.init(
            day: dto.day,
            category: cat,
            hour: dto.hour,
            transactionCount: dto.transactionCount,
            totalSpent: Decimal(apiNumber: dto.totalSpent),
            averageSpent: Decimal(apiNumber: dto.averageSpent),
            vulnerabilityScore: dto.vulnerabilityScore
        )
    }
}

extension NudgeGoal {
    init(dto: Components.Schemas.NudgeGoalDTO) {
        let cats = dto.targetCategories.compactMap(ExpenseCategory.init(rawValue:))
        self.init(
            goalName: dto.goalName,
            targetAmount: Decimal(apiNumber: dto.targetAmount),
            currentAmount: Decimal(apiNumber: dto.currentAmount),
            rescuedCashTotal: Decimal(apiNumber: dto.rescuedCashTotal),
            currency: dto.currency,
            targetCategories: cats.isEmpty ? defaultImpulsiveCategories : cats,
            notificationsEnabled: dto.notificationsEnabled,
            progressPct: dto.progressPct,
            createdAt: dto.createdAt,
            updatedAt: dto.updatedAt
        )
    }
}

extension UpsertNudgeGoalInput {
    var dto: Components.Schemas.UpsertNudgeGoalRequest {
        .init(
            currency: currency,
            currentAmount: currentAmount?.apiNumber,
            goalName: goalName,
            notificationsEnabled: notificationsEnabled,
            targetAmount: targetAmount.apiNumber,
            targetCategories: targetCategories.map(\.rawValue)
        )
    }
}

extension NudgePrediction {
    init(dto: Components.Schemas.NudgePredictionDTO) throws {
        let cat = ExpenseCategory(rawValue: dto.criticalCategory) ?? .other
        self.init(
            loggedNudgeId: dto.loggedNudgeId,
            calculatedAt: dto.calculatedAt,
            currency: dto.currency,
            analyzedExpensesCount: dto.analyzedExpensesCount,
            criticalDay: dto.criticalDay,
            criticalCategory: cat,
            averageCriticalHour: dto.averageCriticalHour,
            vulnerabilityScore: dto.vulnerabilityScore,
            estimatedSavings: Decimal(apiNumber: dto.estimatedSavings),
            triggerTime: NudgeTriggerTime(dto: dto.triggerTime),
            suggestedMessage: dto.suggestedMessage,
            topClusters: try dto.topClusters.map(RiskCluster.init(dto:)),
            missingRates: dto.missingRates
        )
    }
}

extension NudgeLog {
    init(dto: Components.Schemas.NudgeLogDTO) throws {
        let cat = ExpenseCategory(rawValue: dto.criticalCategory) ?? .other
        let oc = NudgeOutcome(rawValue: dto.outcome) ?? .pending
        self.init(
            id: dto.id,
            criticalDay: dto.criticalDay,
            criticalCategory: cat,
            criticalHour: dto.criticalHour,
            triggerTime: NudgeTriggerTime(dto: dto.triggerTime),
            vulnerabilityScore: dto.vulnerabilityScore,
            nudgeMessage: dto.nudgeMessage,
            estimatedSaved: Decimal(apiNumber: dto.estimatedSaved),
            currency: dto.currency,
            outcome: oc,
            actualSaved: dto.actualSaved.map { Decimal(apiNumber: $0) },
            createdAt: dto.createdAt,
            resolvedAt: dto.resolvedAt
        )
    }
}

extension ResolveNudgeInput {
    var dto: Components.Schemas.ResolveNudgeRequest {
        .init(actualSaved: actualSaved?.apiNumber, outcome: outcome.rawValue)
    }
}

extension NudgeStats {
    init(dto: Components.Schemas.NudgeStatsDTO) {
        self.init(
            totalNudges: dto.totalNudges,
            pendingCount: dto.pendingCount,
            avoidedCount: dto.avoidedCount,
            spentCount: dto.spentCount,
            dismissedCount: dto.dismissedCount,
            avoidanceRatePct: dto.avoidanceRatePct,
            rescuedCashTotal: Decimal(apiNumber: dto.rescuedCashTotal),
            currency: dto.currency
        )
    }
}

extension NudgeDashboard {
    init(dto: Components.Schemas.NudgeDashboardDTO) throws {
        self.init(
            goal: dto.goal.map(NudgeGoal.init(dto:)),
            stats: NudgeStats(dto: dto.stats),
            recentNudges: try dto.recentNudges.map(NudgeLog.init(dto:))
        )
    }
}

extension EquitySignal {
    init(dto: Components.Schemas.EquitySignal) {
        switch dto {
        case .buy: self = .buy
        case .hold: self = .hold
        case .sell: self = .sell
        }
    }
}

extension EquityIndicators {
    init(dto: Components.Schemas.EquityIndicatorsDTO) {
        self.init(
            close: Decimal(apiNumber: dto.close).roundedToCurrency(),
            volume: dto.volume,
            rsi: dto.rsi,
            macdHistogram: dto.macdHistogram,
            macdLine: dto.macdLine,
            macdSignal: dto.macdSignal,
            bbUpper: dto.bbUpper.map { Decimal(apiNumber: $0).roundedToCurrency() },
            bbLower: dto.bbLower.map { Decimal(apiNumber: $0).roundedToCurrency() },
            bbPctB: dto.bbPctB,
            sma50: dto.sma50.map { Decimal(apiNumber: $0).roundedToCurrency() },
            sma200: dto.sma200.map { Decimal(apiNumber: $0).roundedToCurrency() },
            volumeAvg20d: dto.volumeAvg20d,
            volumeSpike: dto.volumeSpike
        )
    }
}

extension EquityInsight {
    init(dto: Components.Schemas.EquityInsightDTO) {
        self.init(
            ticker: dto.ticker,
            signal: EquitySignal(dto: dto.signal),
            score: dto.score,
            emoji: dto.emoji,
            reasons: dto.reasons,
            aiSummary: dto.aiSummary,
            aiNote: dto.aiNote,
            indicators: EquityIndicators(dto: dto.indicators)
        )
    }
}
