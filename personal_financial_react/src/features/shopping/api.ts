import { http, request } from '@/lib/http'
import { isMockApi } from '@/lib/mock'
import { mockShoppingApi } from './mockApi'
import type {
  CreateShoppingItemInput,
  CreateShoppingListInput,
  PatchShoppingItemInput,
  Product,
  ProductInput,
  ProductPriceComparison,
  ShoppingListDetail,
  ShoppingListItem,
  ShoppingListStatus,
  ShoppingListSummary,
  Store,
  StoreInput,
  UpdateShoppingListInput,
} from './types'

/**
 * Backend contract (wanaka_personal_financial; session cookie, 401 when missing;
 * write endpoints require a current investor profile else 403 INVESTOR_PROFILE_REQUIRED/EXPIRED):
 *   GET/POST/PUT/PATCH/DELETE  /stores[/:id]
 *   GET/POST/PUT/PATCH/DELETE  /products[/:id]  (GET supports ?q=)
 *   GET                        /products/:id/prices?currency=USD
 *   GET/POST/PUT/PATCH/DELETE  /shopping-lists[/:id]  (GET ?status=&storeId=&from=&to=; DELETE ?deleteExpense=)
 *   POST                       /shopping-lists/:id/complete
 *   POST                       /shopping-lists/:id/reopen
 *   POST/PUT/PATCH/DELETE      /shopping-lists/:id/items[/:itemId]
 */
export interface ShoppingApi {
  listStores(): Promise<Store[]>
  createStore(input: StoreInput): Promise<Store>
  updateStore(id: string, input: StoreInput): Promise<Store>
  deleteStore(id: string): Promise<void>

  listProducts(q?: string): Promise<Product[]>
  createProduct(input: ProductInput): Promise<Product>
  updateProduct(id: string, input: ProductInput): Promise<Product>
  deleteProduct(id: string): Promise<void>
  productPrices(id: string, currency: string): Promise<ProductPriceComparison>

  listShoppingLists(filters?: {
    status?: ShoppingListStatus
    storeId?: string
  }): Promise<ShoppingListSummary[]>
  getShoppingList(id: string): Promise<ShoppingListDetail>
  createShoppingList(input: CreateShoppingListInput): Promise<ShoppingListDetail>
  updateShoppingList(id: string, input: UpdateShoppingListInput): Promise<ShoppingListDetail>
  deleteShoppingList(id: string, deleteExpense?: boolean): Promise<void>
  completeShoppingList(id: string): Promise<ShoppingListDetail>
  reopenShoppingList(id: string): Promise<ShoppingListDetail>

  addItem(listId: string, input: CreateShoppingItemInput): Promise<ShoppingListItem>
  patchItem(listId: string, itemId: string, input: PatchShoppingItemInput): Promise<ShoppingListItem>
  deleteItem(listId: string, itemId: string): Promise<void>
}

const httpShoppingApi: ShoppingApi = {
  listStores: () => request(http.get<Store[]>('/stores')),
  createStore: (input) => request(http.post<Store>('/stores', input)),
  updateStore: (id, input) => request(http.put<Store>(`/stores/${id}`, input)),
  deleteStore: (id) => request(http.delete<void>(`/stores/${id}`)),

  listProducts: (q) => request(http.get<Product[]>('/products', { params: q ? { q } : undefined })),
  createProduct: (input) => request(http.post<Product>('/products', input)),
  updateProduct: (id, input) => request(http.put<Product>(`/products/${id}`, input)),
  deleteProduct: (id) => request(http.delete<void>(`/products/${id}`)),
  productPrices: (id, currency) =>
    request(http.get<ProductPriceComparison>(`/products/${id}/prices`, { params: { currency } })),

  listShoppingLists: (filters) =>
    request(http.get<ShoppingListSummary[]>('/shopping-lists', { params: filters })),
  getShoppingList: (id) => request(http.get<ShoppingListDetail>(`/shopping-lists/${id}`)),
  createShoppingList: (input) => request(http.post<ShoppingListDetail>('/shopping-lists', input)),
  updateShoppingList: (id, input) =>
    request(http.put<ShoppingListDetail>(`/shopping-lists/${id}`, input)),
  deleteShoppingList: (id, deleteExpense = false) =>
    request(http.delete<void>(`/shopping-lists/${id}`, { params: { deleteExpense } })),
  completeShoppingList: (id) =>
    request(http.post<ShoppingListDetail>(`/shopping-lists/${id}/complete`)),
  reopenShoppingList: (id) => request(http.post<ShoppingListDetail>(`/shopping-lists/${id}/reopen`)),

  addItem: (listId, input) =>
    request(http.post<ShoppingListItem>(`/shopping-lists/${listId}/items`, input)),
  patchItem: (listId, itemId, input) =>
    request(http.patch<ShoppingListItem>(`/shopping-lists/${listId}/items/${itemId}`, input)),
  deleteItem: (listId, itemId) =>
    request(http.delete<void>(`/shopping-lists/${listId}/items/${itemId}`)),
}

export const shoppingApi: ShoppingApi = isMockApi ? mockShoppingApi : httpShoppingApi
