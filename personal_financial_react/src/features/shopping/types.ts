import type { ExpenseCategory } from '@/features/expenses/types'

export const PRICING_UNITS = ['unit', 'kg', 'g', 'lb', 'oz'] as const
export type PricingUnit = (typeof PRICING_UNITS)[number]

export type ShoppingListStatus = 'open' | 'completed'

export interface Store {
  id: string
  name: string
  address: string | null
  latitude: number | null
  longitude: number | null
  createdAt: string
  updatedAt: string
}

export interface StoreInput {
  name: string
  address: string | null
  latitude: number | null
  longitude: number | null
}

export interface Product {
  id: string
  name: string
  brand: string | null
  presentation: string | null
  defaultUnit: PricingUnit
  createdAt: string
  updatedAt: string
}

export interface ProductInput {
  name: string
  brand: string | null
  presentation: string | null
  defaultUnit: PricingUnit
}

export interface ShoppingListItem {
  id: string
  shoppingListId: string
  product: Product
  unit: PricingUnit
  quantity: number
  unitPrice: number | null
  totalPrice: number | null
  purchased: boolean
  notes: string | null
  position: number
  createdAt: string
  updatedAt: string
}

export interface CreateShoppingItemInput {
  productId: string
  unit?: PricingUnit
  quantity: number
  unitPrice?: number | null
  totalPrice?: number | null
  purchased?: boolean
  notes?: string | null
}

export interface PatchShoppingItemInput {
  unit?: PricingUnit
  quantity?: number
  unitPrice?: number | null
  totalPrice?: number | null
  purchased?: boolean
  notes?: string | null
}

export interface ShoppingListSummary {
  id: string
  store: Store
  title: string | null
  shoppingDate: string
  currency: string
  category: ExpenseCategory
  status: ShoppingListStatus
  expenseId: string | null
  itemCount: number
  purchasedCount: number
  totalAmount: number
  createdAt: string
  updatedAt: string
  completedAt: string | null
}

export interface ShoppingListDetail extends ShoppingListSummary {
  notes: string | null
  items: ShoppingListItem[]
}

export interface CreateShoppingListInput {
  storeId: string
  title: string | null
  shoppingDate: string
  currency: string
  category: ExpenseCategory
  notes: string | null
  items?: CreateShoppingItemInput[]
}

export interface UpdateShoppingListInput {
  storeId: string
  title: string | null
  shoppingDate: string
  currency: string
  category: ExpenseCategory
  notes: string | null
}

export interface PriceObservation {
  shoppingListId: string
  date: string
  unit: PricingUnit
  quantity: number
  unitPrice: number
  totalPrice: number
  currency: string
  normalizedUnitPrice: number
}

export interface StorePriceSummary {
  store: Store
  latestNormalizedPrice: number
  minNormalizedPrice: number
  avgNormalizedPrice: number
  observationCount: number
  lastPurchasedAt: string
  latestUnit: PricingUnit
  latestUnitPrice: number
  latestCurrency: string
  observations: PriceObservation[]
}

export interface ProductPriceComparison {
  product: Product
  currency: string
  normalizedUnit: string
  cheapestStoreId: string | null
  stores: StorePriceSummary[]
  missingRates: string[]
  fx: { asOf: string; source: string }
}
