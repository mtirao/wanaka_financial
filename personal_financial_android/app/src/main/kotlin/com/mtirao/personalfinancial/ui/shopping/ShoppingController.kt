package com.mtirao.personalfinancial.ui.shopping

import com.mtirao.personalfinancial.core.model.CreateShoppingItemInput
import com.mtirao.personalfinancial.core.model.CreateShoppingListInput
import com.mtirao.personalfinancial.core.model.Product
import com.mtirao.personalfinancial.core.model.ProductInput
import com.mtirao.personalfinancial.core.model.ProductPriceComparison
import com.mtirao.personalfinancial.core.model.ShoppingListDetail
import com.mtirao.personalfinancial.core.model.ShoppingListShareInfo
import com.mtirao.personalfinancial.core.model.ShoppingListSummary
import com.mtirao.personalfinancial.core.model.Store
import com.mtirao.personalfinancial.core.model.StoreInput
import com.mtirao.personalfinancial.core.model.UpdateShoppingItemInput
import com.mtirao.personalfinancial.core.model.UpdateShoppingListInput
import com.mtirao.personalfinancial.core.network.ApiError
import com.mtirao.personalfinancial.data.SessionStore
import com.mtirao.personalfinancial.data.SyncService
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update

data class ShoppingUiState(
    val lists: List<ShoppingListSummary> = emptyList(),
    val stores: List<Store> = emptyList(),
    val products: List<Product> = emptyList(),
    val isLoading: Boolean = false,
    val loadError: String? = null,
)

class ShoppingController(
    private val sessionStore: SessionStore,
    private val syncService: SyncService,
) {
    private val _state = MutableStateFlow(ShoppingUiState())
    val state: StateFlow<ShoppingUiState> = _state.asStateFlow()

    suspend fun loadAll() {
        _state.update { it.copy(isLoading = true, loadError = null) }
        try {
            val (lists, stores, products) = coroutineScope {
                val l = async { sessionStore.run { it.shoppingLists() } }
                val s = async { sessionStore.run { it.stores() } }
                val p = async { sessionStore.run { it.products() } }
                Triple(l.await(), s.await(), p.await())
            }
            _state.update {
                it.copy(
                    lists = lists,
                    stores = stores,
                    products = products,
                    isLoading = false,
                    loadError = null,
                )
            }
        } catch (e: ApiError) {
            if (!e.isUnauthorized) _state.update { it.copy(isLoading = false, loadError = e.errorDescription) }
            else _state.update { it.copy(isLoading = false) }
        } catch (t: Throwable) {
            _state.update { it.copy(isLoading = false, loadError = t.localizedMessage ?: "Couldn’t load shopping data.") }
        }
    }

    suspend fun loadListDetail(id: String): ShoppingListDetail =
        sessionStore.run { it.shoppingList(id) }

    suspend fun createList(input: CreateShoppingListInput): ShoppingListDetail {
        val created = sessionStore.run { it.createShoppingList(input) }
        loadAll()
        return created
    }

    suspend fun updateList(id: String, input: UpdateShoppingListInput): ShoppingListDetail {
        val updated = sessionStore.run { it.updateShoppingList(id, input) }
        loadAll()
        return updated
    }

    suspend fun deleteList(id: String, deleteExpense: Boolean) {
        sessionStore.run { it.deleteShoppingList(id, deleteExpense) }
        if (deleteExpense) syncService.notifyExpensesChanged()
        loadAll()
    }

    suspend fun completeList(id: String): ShoppingListDetail {
        val completed = sessionStore.run { it.completeShoppingList(id) }
        syncService.notifyExpensesChanged()
        loadAll()
        return completed
    }

    suspend fun reopenList(id: String): ShoppingListDetail {
        val reopened = sessionStore.run { it.reopenShoppingList(id) }
        loadAll()
        return reopened
    }

    suspend fun duplicateList(id: String): ShoppingListDetail {
        val duplicated = sessionStore.run { it.duplicateShoppingList(id) }
        loadAll()
        return duplicated
    }

    suspend fun shareList(id: String): ShoppingListShareInfo =
        sessionStore.run { it.shareShoppingList(id) }

    suspend fun revokeShare(id: String) {
        sessionStore.run { it.revokeShoppingListShare(id) }
    }

    suspend fun addItem(listId: String, input: CreateShoppingItemInput) {
        sessionStore.run { it.addShoppingItem(listId, input) }
    }

    suspend fun updateItem(listId: String, itemId: String, input: UpdateShoppingItemInput) {
        sessionStore.run { it.updateShoppingItem(listId, itemId, input) }
    }

    suspend fun deleteItem(listId: String, itemId: String) {
        sessionStore.run { it.deleteShoppingItem(listId, itemId) }
    }

    suspend fun createStore(input: StoreInput): Store {
        val created = sessionStore.run { it.createStore(input) }
        loadAll()
        return created
    }

    suspend fun updateStore(id: String, input: StoreInput): Store {
        val updated = sessionStore.run { it.updateStore(id, input) }
        loadAll()
        return updated
    }

    suspend fun deleteStore(id: String) {
        sessionStore.run { it.deleteStore(id) }
        loadAll()
    }

    suspend fun createProduct(input: ProductInput): Product {
        val created = sessionStore.run { it.createProduct(input) }
        loadAll()
        return created
    }

    suspend fun updateProduct(id: String, input: ProductInput): Product {
        val updated = sessionStore.run { it.updateProduct(id, input) }
        loadAll()
        return updated
    }

    suspend fun deleteProduct(id: String) {
        sessionStore.run { it.deleteProduct(id) }
        loadAll()
    }

    suspend fun productPrices(productId: String, currency: String): ProductPriceComparison =
        sessionStore.run { it.productPrices(productId, currency) }
}
