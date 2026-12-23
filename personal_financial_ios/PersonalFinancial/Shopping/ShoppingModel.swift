import Foundation
import Observation
import PersonalFinancialKit

/// State and backend operations for shopping lists, stores, products, and price comparisons.
@MainActor
@Observable
final class ShoppingModel {
    private let session: SessionStore

    var lists: [ShoppingListSummary] = []
    var stores: [Store] = []
    var products: [Product] = []
    var baseCurrency: String = Preferences.default.baseCurrency
    var isLoading = false
    var loadError: String?

    init(session: SessionStore) {
        self.session = session
    }

    func loadAll() async {
        isLoading = true
        loadError = nil
        defer { isLoading = false }
        do {
            async let loadedLists = session.run { try await $0.shoppingLists() }
            async let loadedStores = session.run { try await $0.stores() }
            async let loadedProducts = session.run { try await $0.products() }
            async let prefs = session.run { try await $0.preferences() }
            lists = try await loadedLists
            stores = try await loadedStores
            products = try await loadedProducts
            baseCurrency = (try? await prefs)?.baseCurrency ?? baseCurrency
        } catch is CancellationError {
            return
        } catch {
            loadError = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    // MARK: Stores

    func createStore(_ input: StoreInput) async throws -> Store {
        let created = try await session.run { try await $0.createStore(input) }
        stores.append(created)
        stores.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return created
    }

    func updateStore(id: String, _ input: StoreInput) async throws -> Store {
        let updated = try await session.run { try await $0.updateStore(id: id, input) }
        if let idx = stores.firstIndex(where: { $0.id == id }) {
            stores[idx] = updated
            stores.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
        return updated
    }

    func deleteStore(id: String) async throws {
        try await session.run { try await $0.deleteStore(id: id) }
        stores.removeAll { $0.id == id }
    }

    // MARK: Products

    func createProduct(_ input: ProductInput) async throws -> Product {
        let created = try await session.run { try await $0.createProduct(input) }
        products.append(created)
        products.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return created
    }

    func updateProduct(id: String, _ input: ProductInput) async throws -> Product {
        let updated = try await session.run { try await $0.updateProduct(id: id, input) }
        if let idx = products.firstIndex(where: { $0.id == id }) {
            products[idx] = updated
            products.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
        return updated
    }

    func deleteProduct(id: String) async throws {
        try await session.run { try await $0.deleteProduct(id: id) }
        products.removeAll { $0.id == id }
    }

    func productPrices(id: String) async throws -> ProductPriceComparison {
        try await session.run { try await $0.productPrices(id: id, currency: self.baseCurrency) }
    }

    // MARK: Shopping Lists

    func fetchList(id: String) async throws -> ShoppingListDetail {
        try await session.run { try await $0.shoppingList(id: id) }
    }

    func createList(_ input: CreateShoppingListInput) async throws -> ShoppingListDetail {
        let created = try await session.run { try await $0.createShoppingList(input) }
        await loadAll()
        return created
    }

    func updateList(id: String, _ input: UpdateShoppingListInput) async throws -> ShoppingListDetail {
        let updated = try await session.run { try await $0.updateShoppingList(id: id, input) }
        await loadAll()
        if updated.status == .completed {
            NotificationCenter.default.post(name: .expensesDidChange, object: nil)
        }
        return updated
    }

    func deleteList(id: String, deleteExpense: Bool) async throws {
        try await session.run { try await $0.deleteShoppingList(id: id, deleteExpense: deleteExpense) }
        lists.removeAll { $0.id == id }
        if deleteExpense {
            NotificationCenter.default.post(name: .expensesDidChange, object: nil)
        }
    }

    func completeList(id: String) async throws -> ShoppingListDetail {
        let completed = try await session.run { try await $0.completeShoppingList(id: id) }
        await loadAll()
        NotificationCenter.default.post(name: .expensesDidChange, object: nil)
        return completed
    }

    func reopenList(id: String) async throws -> ShoppingListDetail {
        let reopened = try await session.run { try await $0.reopenShoppingList(id: id) }
        await loadAll()
        return reopened
    }

    func duplicateList(id: String) async throws -> ShoppingListDetail {
        let duplicated = try await session.run { try await $0.duplicateShoppingList(id: id) }
        await loadAll()
        return duplicated
    }

    func shareList(id: String) async throws -> ShoppingListShareInfo {
        try await session.run { try await $0.shareShoppingList(id: id) }
    }

    func revokeShare(id: String) async throws {
        try await session.run { try await $0.revokeShoppingListShare(id: id) }
    }

    func addItem(listId: String, _ input: CreateShoppingItemInput) async throws -> ShoppingListItem {
        let item = try await session.run { try await $0.addShoppingItem(listId: listId, input) }
        NotificationCenter.default.post(name: .expensesDidChange, object: nil)
        return item
    }

    func updateItem(listId: String, itemId: String, _ input: UpdateShoppingItemInput) async throws -> ShoppingListItem {
        let item = try await session.run { try await $0.updateShoppingItem(listId: listId, itemId: itemId, input) }
        NotificationCenter.default.post(name: .expensesDidChange, object: nil)
        return item
    }

    func deleteItem(listId: String, itemId: String) async throws {
        try await session.run { try await $0.deleteShoppingItem(listId: listId, itemId: itemId) }
        NotificationCenter.default.post(name: .expensesDidChange, object: nil)
    }
}
