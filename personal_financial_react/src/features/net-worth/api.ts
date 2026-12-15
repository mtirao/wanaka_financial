import { http, request } from '@/lib/http'
import { isMockApi } from '@/lib/mock'
import type { AssetCategory, AssetKind } from '@/features/assets/types'
import { mockNetWorthApi } from './mockApi'

export interface NetWorthPoint {
  /** YYYY-MM-DD — one point per date on which any valuation or expense was recorded. */
  date: string
  assets: number
  liabilities: number
  expenses: number
  netWorth: number
}

export interface CategoryTotal {
  kind: AssetKind
  category: AssetCategory
  /** Current value converted to the summary currency. */
  value: number
  count: number
}

export interface NetWorthSummary {
  currency: string
  /** Latest valuation or expense date across all items, or null when there are none. */
  asOf: string | null
  totalAssets: number
  totalLiabilities: number
  totalExpenses: number
  netWorth: number
  assetCount: number
  liabilityCount: number
  expenseCount: number
  /** Sorted by value, largest first. */
  byCategory: CategoryTotal[]
  /** Oldest first. */
  history: NetWorthPoint[]
  /** Currencies held without a known exchange rate; those items are left out of every total. */
  missingRates: string[]
  fx: { asOf: string; source: string }
}

/**
 * Backend contract — personal_financial_backend computes it from the user's assets,
 * valuations, expenses and its FX rates (`NetWorth.summarize`):
 *   GET /net-worth?currency=USD   -> 200 NetWorthSummary
 *
 * Net worth = totalAssets - totalLiabilities - totalExpenses.
 * History semantics: on each date, every holding counts at its latest valuation on or before that
 * date (items not yet valued count as 0) and expenses accumulate through that date. Amounts are
 * converted with the *current* FX rates.
 */
export interface NetWorthApi {
  get(currency: string): Promise<NetWorthSummary>
}

const httpNetWorthApi: NetWorthApi = {
  get: (currency) => request(http.get<NetWorthSummary>('/net-worth', { params: { currency } })),
}

export const netWorthApi: NetWorthApi = isMockApi ? mockNetWorthApi : httpNetWorthApi
