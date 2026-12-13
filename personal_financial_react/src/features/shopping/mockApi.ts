import type { Expense } from '@/features/expenses/types'
import { convert, sampleRates } from '@/features/fx/api'
import { requireCurrentMockProfile } from '@/features/investor-profile/mockStore'
import { todayIso } from '@/lib/format'
import { ApiError } from '@/lib/http'
import { mockDelay, newId } from '@/lib/mock'
import type { ShoppingApi } from './api'
import type {
  PriceObservation,
  Product,
  ShoppingListDetail,
  ShoppingListItem,
  ShoppingListSummary,
  Store,
  StorePriceSummary,
} from './types'
import { isWeightUnit, round2, round4, toKgFactor } from './units'

const STORES_KEY = 'pf.mock.stores'
const PRODUCTS_KEY = 'pf.mock.products'
const LISTS_KEY = 'pf.mock.shoppingLists'
const EXPENSES_KEY = 'pf.mock.expenses'

interface StoredList {
  id: string
  storeId: string
  title: string | null
  shoppingDate: string
  currency: string
  category: ShoppingListDetail['category']
  status: ShoppingListDetail['status']
  expenseId: string | null
  notes: string | null
  items: {
    id: string
    shoppingListId: string
    productId: string
    unit: ShoppingListItem['unit']
    quantity: number
    unitPrice: number | null
    totalPrice: number | null
    purchased: boolean
    notes: string | null
    position: number
    createdAt: string
    updatedAt: string
  }[]
  createdAt: string
  updatedAt: string
  completedAt: string | null
}

function loadJson<T>(key: string): T[] {
  try {
    const raw = localStorage.getItem(key)
    if (raw) return JSON.parse(raw) as T[]
  } catch {
    // ignore corrupted mock storage
  }
  return []
}

function saveJson<T>(key: string, data: T[]) {
  localStorage.setItem(key, JSON.stringify(data))
}

function resolvePrices(qty: number, unitPrice: number | null, totalPrice: number | null) {
  if (unitPrice !== null && totalPrice !== null) return { unitPrice: round4(unitPrice), totalPrice: round2(totalPrice) }
  if (unitPrice !== null) return { unitPrice: round4(unitPrice), totalPrice: round2(unitPrice * qty) }
  if (totalPrice !== null && qty > 0) return { unitPrice: round4(totalPrice / qty), totalPrice: round2(totalPrice) }
  return { unitPrice: null, totalPrice: null }
}

function hydrateList(raw: StoredList, stores: Store[], products: Product[]): ShoppingListDetail {
  const store = stores.find((s) => s.id === raw.storeId)
  if (!store) throw new ApiError('Store not found', 404, 'STORE_NOT_FOUND')
  const prodMap = new Map(products.map((p) => [p.id, p]))
  const items: ShoppingListItem[] = []
  for (const it of raw.items) {
    const product = prodMap.get(it.productId)
    if (!product) continue
    items.push({ ...it, product })
  }
  const purchasedItems = items.filter((i) => i.purchased)
  const totalAmount = round2(
    purchasedItems.reduce((sum, i) => sum + (i.totalPrice ?? (i.unitPrice !== null ? round2(i.unitPrice * i.quantity) : 0)), 0),
  )
  return {
    id: raw.id,
    store,
    title: raw.title,
    shoppingDate: raw.shoppingDate,
    currency: raw.currency,
    category: raw.category,
    status: raw.status,
    expenseId: raw.expenseId,
    notes: raw.notes,
    itemCount: items.length,
    purchasedCount: purchasedItems.length,
    totalAmount,
    items,
    createdAt: raw.createdAt,
    updatedAt: raw.updatedAt,
    completedAt: raw.completedAt,
  }
}

function syncLinkedExpense(list: StoredList, store: Store, total: number) {
  const expenses = loadJson<Expense>(EXPENSES_KEY)
  const now = new Date().toISOString()
  const desc = list.title ? `${store.name} — ${list.title}` : store.name
  if (list.expenseId) {
    const idx = expenses.findIndex((e) => e.id === list.expenseId)
    if (idx !== -1) {
      expenses[idx] = {
        ...expenses[idx],
        date: list.shoppingDate,
        amount: total,
        currency: list.currency,
        category: list.category,
        description: desc,
        shoppingListId: list.id,
        updatedAt: now,
      }
      saveJson(EXPENSES_KEY, expenses)
      return list.expenseId
    }
  }
  const expenseId = newId('exp')
  expenses.push({
    id: expenseId,
    date: list.shoppingDate,
    amount: total,
    currency: list.currency,
    category: list.category,
    description: desc,
    shoppingListId: list.id,
    createdAt: now,
    updatedAt: now,
  })
  saveJson(EXPENSES_KEY, expenses)
  return expenseId
}

export const mockShoppingApi: ShoppingApi = {
  async listStores() {
    await mockDelay()
    return loadJson<Store>(STORES_KEY).sort((a, b) => a.name.localeCompare(b.name))
  },

  async createStore(input) {
    await mockDelay(250)
    requireCurrentMockProfile()
    const now = new Date().toISOString()
    const store: Store = { ...input, id: newId('store'), createdAt: now, updatedAt: now }
    saveJson(STORES_KEY, [...loadJson<Store>(STORES_KEY), store])
    return store
  },

  async updateStore(id, input) {
    await mockDelay(250)
    requireCurrentMockProfile()
    const stores = loadJson<Store>(STORES_KEY)
    const idx = stores.findIndex((s) => s.id === id)
    if (idx === -1) throw new ApiError('Store not found', 404, 'STORE_NOT_FOUND')
    const updated: Store = { ...stores[idx], ...input, updatedAt: new Date().toISOString() }
    stores[idx] = updated
    saveJson(STORES_KEY, stores)
    return updated
  },

  async deleteStore(id) {
    await mockDelay()
    const lists = loadJson<StoredList>(LISTS_KEY)
    if (lists.some((l) => l.storeId === id)) {
      throw new ApiError('This store is used by one or more shopping lists.', 409, 'STORE_IN_USE')
    }
    saveJson(STORES_KEY, loadJson<Store>(STORES_KEY).filter((s) => s.id !== id))
  },

  async listProducts(q) {
    await mockDelay()
    const needle = (q ?? '').trim().toLowerCase()
    return loadJson<Product>(PRODUCTS_KEY)
      .filter(
        (p) =>
          !needle ||
          p.name.toLowerCase().includes(needle) ||
          (p.brand?.toLowerCase().includes(needle) ?? false) ||
          (p.presentation?.toLowerCase().includes(needle) ?? false),
      )
      .sort((a, b) => a.name.localeCompare(b.name))
  },

  async createProduct(input) {
    await mockDelay(250)
    requireCurrentMockProfile()
    const products = loadJson<Product>(PRODUCTS_KEY)
    const dup = products.some(
      (p) =>
        p.name.toLowerCase() === input.name.trim().toLowerCase() &&
        (p.brand ?? '').toLowerCase() === (input.brand ?? '').trim().toLowerCase() &&
        (p.presentation ?? '').toLowerCase() === (input.presentation ?? '').trim().toLowerCase(),
    )
    if (dup) throw new ApiError('A product with the same name, brand, and presentation already exists.', 409, 'PRODUCT_ALREADY_EXISTS')
    const now = new Date().toISOString()
    const product: Product = { ...input, id: newId('prod'), createdAt: now, updatedAt: now }
    saveJson(PRODUCTS_KEY, [...products, product])
    return product
  },

  async updateProduct(id, input) {
    await mockDelay(250)
    requireCurrentMockProfile()
    const products = loadJson<Product>(PRODUCTS_KEY)
    const idx = products.findIndex((p) => p.id === id)
    if (idx === -1) throw new ApiError('Product not found', 404, 'PRODUCT_NOT_FOUND')
    const updated: Product = { ...products[idx], ...input, updatedAt: new Date().toISOString() }
    products[idx] = updated
    saveJson(PRODUCTS_KEY, products)
    return updated
  },

  async deleteProduct(id) {
    await mockDelay()
    const lists = loadJson<StoredList>(LISTS_KEY)
    if (lists.some((l) => l.items.some((i) => i.productId === id))) {
      throw new ApiError('This product is used in one or more shopping lists.', 409, 'PRODUCT_IN_USE')
    }
    saveJson(PRODUCTS_KEY, loadJson<Product>(PRODUCTS_KEY).filter((p) => p.id !== id))
  },

  async productPrices(id, currency) {
    await mockDelay()
    const products = loadJson<Product>(PRODUCTS_KEY)
    const product = products.find((p) => p.id === id)
    if (!product) throw new ApiError('Product not found', 404, 'PRODUCT_NOT_FOUND')
    const stores = loadJson<Store>(STORES_KEY)
    const lists = loadJson<StoredList>(LISTS_KEY)
    const fx = sampleRates(currency)
    const missing = new Set<string>()
    const byStore = new Map<string, { store: Store; obs: PriceObservation[] }>()

    for (const l of lists) {
      if (l.status !== 'completed') continue
      const store = stores.find((s) => s.id === l.storeId)
      if (!store) continue
      for (const it of l.items) {
        if (it.productId !== id || !it.purchased || it.unitPrice === null) continue
        const converted = convert(it.unitPrice, l.currency, fx)
        if (converted === null) {
          missing.add(l.currency)
          continue
        }
        const kgFactor = toKgFactor(it.unit)
        const normalizedUnitPrice = kgFactor ? round2(converted / kgFactor) : round2(converted)
        const obs: PriceObservation = {
          shoppingListId: l.id,
          date: l.shoppingDate,
          unit: it.unit,
          quantity: it.quantity,
          unitPrice: it.unitPrice,
          totalPrice: it.totalPrice ?? round2(it.unitPrice * it.quantity),
          currency: l.currency,
          normalizedUnitPrice,
        }
        const entry = byStore.get(store.id) ?? { store, obs: [] }
        entry.obs.push(obs)
        byStore.set(store.id, entry)
      }
    }

    const summaries: StorePriceSummary[] = [...byStore.values()]
      .map(({ store, obs }) => {
        const sorted = [...obs].sort((a, b) => b.date.localeCompare(a.date))
        const latest = sorted[0]
        const prices = sorted.map((o) => o.normalizedUnitPrice)
        return {
          store,
          latestNormalizedPrice: latest.normalizedUnitPrice,
          minNormalizedPrice: Math.min(...prices),
          avgNormalizedPrice: round2(prices.reduce((a, b) => a + b, 0) / prices.length),
          observationCount: sorted.length,
          lastPurchasedAt: latest.date,
          latestUnit: latest.unit,
          latestUnitPrice: latest.unitPrice,
          latestCurrency: latest.currency,
          observations: sorted,
        }
      })
      .sort((a, b) => a.latestNormalizedPrice - b.latestNormalizedPrice)

    const normalizedUnit = isWeightUnit(product.defaultUnit) ? 'kg' : 'unit'
    return {
      product,
      currency,
      normalizedUnit,
      cheapestStoreId: summaries[0]?.store.id ?? null,
      stores: summaries,
      missingRates: [...missing].sort(),
      fx: { asOf: fx.asOf, source: fx.source },
    }
  },

  async listShoppingLists(filters) {
    await mockDelay()
    const stores = loadJson<Store>(STORES_KEY)
    const products = loadJson<Product>(PRODUCTS_KEY)
    return loadJson<StoredList>(LISTS_KEY)
      .filter((l) => (!filters?.status || l.status === filters.status) && (!filters?.storeId || l.storeId === filters.storeId))
      .sort((a, b) => b.shoppingDate.localeCompare(a.shoppingDate) || b.createdAt.localeCompare(a.createdAt))
      .map((l): ShoppingListSummary => {
        const d = hydrateList(l, stores, products)
        return {
          id: d.id,
          store: d.store,
          title: d.title,
          shoppingDate: d.shoppingDate,
          currency: d.currency,
          category: d.category,
          status: d.status,
          expenseId: d.expenseId,
          itemCount: d.itemCount,
          purchasedCount: d.purchasedCount,
          totalAmount: d.totalAmount,
          createdAt: d.createdAt,
          updatedAt: d.updatedAt,
          completedAt: d.completedAt,
        }
      })
  },

  async getShoppingList(id) {
    await mockDelay()
    const raw = loadJson<StoredList>(LISTS_KEY).find((l) => l.id === id)
    if (!raw) throw new ApiError('Shopping list not found', 404, 'SHOPPING_LIST_NOT_FOUND')
    return hydrateList(raw, loadJson<Store>(STORES_KEY), loadJson<Product>(PRODUCTS_KEY))
  },

  async createShoppingList(input) {
    await mockDelay(300)
    requireCurrentMockProfile()
    const stores = loadJson<Store>(STORES_KEY)
    const products = loadJson<Product>(PRODUCTS_KEY)
    if (!stores.some((s) => s.id === input.storeId)) throw new ApiError('Store not found', 404, 'STORE_NOT_FOUND')
    const now = new Date().toISOString()
    const listId = newId('list')
    const raw: StoredList = {
      id: listId,
      storeId: input.storeId,
      title: input.title,
      shoppingDate: input.shoppingDate,
      currency: input.currency,
      category: input.category,
      status: 'open',
      expenseId: null,
      notes: input.notes,
      items: (input.items ?? []).map((it, idx) => {
        const prod = products.find((p) => p.id === it.productId)
        if (!prod) throw new ApiError('Product not found', 404, 'PRODUCT_NOT_FOUND')
        const prices = resolvePrices(it.quantity, it.unitPrice ?? null, it.totalPrice ?? null)
        return {
          id: newId('item'),
          shoppingListId: listId,
          productId: it.productId,
          unit: it.unit ?? prod.defaultUnit,
          quantity: it.quantity,
          unitPrice: prices.unitPrice,
          totalPrice: prices.totalPrice,
          purchased: it.purchased ?? false,
          notes: it.notes ?? null,
          position: idx,
          createdAt: now,
          updatedAt: now,
        }
      }),
      createdAt: now,
      updatedAt: now,
      completedAt: null,
    }
    saveJson(LISTS_KEY, [...loadJson<StoredList>(LISTS_KEY), raw])
    return hydrateList(raw, stores, products)
  },

  async updateShoppingList(id, input) {
    await mockDelay(250)
    requireCurrentMockProfile()
    const lists = loadJson<StoredList>(LISTS_KEY)
    const idx = lists.findIndex((l) => l.id === id)
    if (idx === -1) throw new ApiError('Shopping list not found', 404, 'SHOPPING_LIST_NOT_FOUND')
    const stores = loadJson<Store>(STORES_KEY)
    const products = loadJson<Product>(PRODUCTS_KEY)
    const store = stores.find((s) => s.id === input.storeId)
    if (!store) throw new ApiError('Store not found', 404, 'STORE_NOT_FOUND')
    lists[idx] = { ...lists[idx], ...input, updatedAt: new Date().toISOString() }
    const hydrated = hydrateList(lists[idx], stores, products)
    if (lists[idx].status === 'completed' && hydrated.totalAmount > 0) {
      lists[idx].expenseId = syncLinkedExpense(lists[idx], store, hydrated.totalAmount)
    }
    saveJson(LISTS_KEY, lists)
    return hydrateList(lists[idx], stores, products)
  },

  async deleteShoppingList(id, deleteExpense = false) {
    await mockDelay()
    const lists = loadJson<StoredList>(LISTS_KEY)
    const target = lists.find((l) => l.id === id)
    if (!target) throw new ApiError('Shopping list not found', 404, 'SHOPPING_LIST_NOT_FOUND')
    saveJson(LISTS_KEY, lists.filter((l) => l.id !== id))
    if (deleteExpense && target.expenseId) {
      saveJson(EXPENSES_KEY, loadJson<Expense>(EXPENSES_KEY).filter((e) => e.id !== target.expenseId))
    }
  },

  async completeShoppingList(id) {
    await mockDelay(300)
    requireCurrentMockProfile()
    const lists = loadJson<StoredList>(LISTS_KEY)
    const idx = lists.findIndex((l) => l.id === id)
    if (idx === -1) throw new ApiError('Shopping list not found', 404, 'SHOPPING_LIST_NOT_FOUND')
    const stores = loadJson<Store>(STORES_KEY)
    const products = loadJson<Product>(PRODUCTS_KEY)
    const hydrated = hydrateList(lists[idx], stores, products)
    if (hydrated.shoppingDate > todayIso()) {
      throw new ApiError("Shopping date can't be in the future", 422, 'VALIDATION_FAILED')
    }
    if (hydrated.totalAmount <= 0) {
      throw new ApiError('Mark at least one item as purchased with a positive price before completing.', 422, 'VALIDATION_FAILED')
    }
    const now = new Date().toISOString()
    lists[idx].status = 'completed'
    lists[idx].completedAt = now
    lists[idx].updatedAt = now
    lists[idx].expenseId = syncLinkedExpense(lists[idx], hydrated.store, hydrated.totalAmount)
    saveJson(LISTS_KEY, lists)
    return hydrateList(lists[idx], stores, products)
  },

  async reopenShoppingList(id) {
    await mockDelay(250)
    requireCurrentMockProfile()
    const lists = loadJson<StoredList>(LISTS_KEY)
    const idx = lists.findIndex((l) => l.id === id)
    if (idx === -1) throw new ApiError('Shopping list not found', 404, 'SHOPPING_LIST_NOT_FOUND')
    lists[idx].status = 'open'
    lists[idx].completedAt = null
    lists[idx].updatedAt = new Date().toISOString()
    saveJson(LISTS_KEY, lists)
    return hydrateList(lists[idx], loadJson<Store>(STORES_KEY), loadJson<Product>(PRODUCTS_KEY))
  },

  async addItem(listId, input) {
    await mockDelay(200)
    requireCurrentMockProfile()
    const lists = loadJson<StoredList>(LISTS_KEY)
    const idx = lists.findIndex((l) => l.id === listId)
    if (idx === -1) throw new ApiError('Shopping list not found', 404, 'SHOPPING_LIST_NOT_FOUND')
    const products = loadJson<Product>(PRODUCTS_KEY)
    const prod = products.find((p) => p.id === input.productId)
    if (!prod) throw new ApiError('Product not found', 404, 'PRODUCT_NOT_FOUND')
    const now = new Date().toISOString()
    const prices = resolvePrices(input.quantity, input.unitPrice ?? null, input.totalPrice ?? null)
    const rawItem = {
      id: newId('item'),
      shoppingListId: listId,
      productId: prod.id,
      unit: input.unit ?? prod.defaultUnit,
      quantity: input.quantity,
      unitPrice: prices.unitPrice,
      totalPrice: prices.totalPrice,
      purchased: input.purchased ?? false,
      notes: input.notes ?? null,
      position: lists[idx].items.length,
      createdAt: now,
      updatedAt: now,
    }
    lists[idx].items.push(rawItem)
    saveJson(LISTS_KEY, lists)
    return { ...rawItem, product: prod }
  },

  async patchItem(listId, itemId, input) {
    await mockDelay(150)
    requireCurrentMockProfile()
    const lists = loadJson<StoredList>(LISTS_KEY)
    const lIdx = lists.findIndex((l) => l.id === listId)
    if (lIdx === -1) throw new ApiError('Shopping list not found', 404, 'SHOPPING_LIST_NOT_FOUND')
    const iIdx = lists[lIdx].items.findIndex((i) => i.id === itemId)
    if (iIdx === -1) throw new ApiError('Item not found', 404, 'SHOPPING_ITEM_NOT_FOUND')
    const existing = lists[lIdx].items[iIdx]
    const qty = input.quantity ?? existing.quantity
    let unitPrice = existing.unitPrice
    let totalPrice = existing.totalPrice
    if (input.unitPrice !== undefined && input.totalPrice === undefined) {
      const r = resolvePrices(qty, input.unitPrice, null)
      unitPrice = r.unitPrice
      totalPrice = r.totalPrice
    } else if (input.totalPrice !== undefined && input.unitPrice === undefined) {
      const r = resolvePrices(qty, null, input.totalPrice)
      unitPrice = r.unitPrice
      totalPrice = r.totalPrice
    } else if (input.unitPrice !== undefined && input.totalPrice !== undefined) {
      const r = resolvePrices(qty, input.unitPrice, input.totalPrice)
      unitPrice = r.unitPrice
      totalPrice = r.totalPrice
    } else if (input.quantity !== undefined && existing.unitPrice !== null) {
      const r = resolvePrices(qty, existing.unitPrice, null)
      unitPrice = r.unitPrice
      totalPrice = r.totalPrice
    }
    const updated = {
      ...existing,
      unit: input.unit ?? existing.unit,
      quantity: qty,
      unitPrice,
      totalPrice,
      purchased: input.purchased ?? existing.purchased,
      notes: input.notes !== undefined ? input.notes : existing.notes,
      updatedAt: new Date().toISOString(),
    }
    lists[lIdx].items[iIdx] = updated
    const stores = loadJson<Store>(STORES_KEY)
    const products = loadJson<Product>(PRODUCTS_KEY)
    const hydrated = hydrateList(lists[lIdx], stores, products)
    if (lists[lIdx].status === 'completed' && hydrated.totalAmount > 0) {
      lists[lIdx].expenseId = syncLinkedExpense(lists[lIdx], hydrated.store, hydrated.totalAmount)
    }
    saveJson(LISTS_KEY, lists)
    const prod = products.find((p) => p.id === updated.productId)!
    return { ...updated, product: prod }
  },

  async deleteItem(listId, itemId) {
    await mockDelay(150)
    const lists = loadJson<StoredList>(LISTS_KEY)
    const lIdx = lists.findIndex((l) => l.id === listId)
    if (lIdx === -1) throw new ApiError('Shopping list not found', 404, 'SHOPPING_LIST_NOT_FOUND')
    lists[lIdx].items = lists[lIdx].items.filter((i) => i.id !== itemId)
    saveJson(LISTS_KEY, lists)
  },
}
