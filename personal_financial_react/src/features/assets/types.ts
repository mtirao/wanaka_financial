/**
 * An "asset" record is anything with a dated value history. `kind` splits it into
 * what the user owns (asset) and what they owe (liability / debt).
 * Liability values are stored as positive amounts owed.
 */
export const ASSET_KINDS = ['asset', 'liability'] as const
export type AssetKind = (typeof ASSET_KINDS)[number]

export const OWNED_CATEGORIES = [
  'cash',
  'bank_account',
  'equity',
  'crypto',
  'retirement',
  'real_estate',
  'vehicle',
  'other',
] as const

export const DEBT_CATEGORIES = [
  'mortgage',
  'car_loan',
  'personal_loan',
  'credit_card',
  'student_loan',
  'other_debt',
] as const

export const ASSET_CATEGORIES = [...OWNED_CATEGORIES, ...DEBT_CATEGORIES] as const
export type AssetCategory = (typeof ASSET_CATEGORIES)[number]

/** One recorded value of an asset at a given date. Never overwritten — history is append-only. */
export interface Valuation {
  id: string
  assetId: string
  value: number
  /** Calendar date the value refers to (YYYY-MM-DD). Unique per asset. */
  valuedAt: string
  note: string | null
  createdAt: string
}

export interface Asset {
  id: string
  kind: AssetKind
  name: string
  category: AssetCategory
  /** ISO 4217 code, fixed at creation. All valuations are in this currency. */
  currency: string
  notes: string | null
  /** Number of shares / units held (equity assets only; null if not set). */
  quantity: number | null
  /** Value of the valuation with the latest `valuedAt`. */
  currentValue: number
  /** `valuedAt` of the current valuation (YYYY-MM-DD). */
  currentValueDate: string
  /** Value of the valuation right before the current one, or null if there is only one. */
  previousValue: number | null
  createdAt: string
  updatedAt: string
}

export interface CreateAssetInput {
  kind: AssetKind
  name: string
  category: AssetCategory
  currency: string
  notes: string | null
  quantity: number | null
  /** Initial valuation. */
  value: number
  valuedAt: string
}

export interface UpdateAssetInput {
  name: string
  category: AssetCategory
  notes: string | null
  quantity: number | null
}

export interface CreateValuationInput {
  value: number
  valuedAt: string
  note: string | null
}

export type EquitySignal = 'BUY' | 'HOLD' | 'SELL'

export interface EquityIndicators {
  close: number
  volume: number
  rsi: number | null
  macdHistogram: number | null
  macdLine: number | null
  macdSignal: number | null
  bbUpper: number | null
  bbLower: number | null
  bbPctB: number | null
  sma50: number | null
  sma200: number | null
  volumeAvg20d: number | null
  volumeSpike: boolean
}

export interface EquityInsight {
  ticker: string
  signal: EquitySignal
  score: number
  emoji: string
  reasons: string[]
  aiSummary: string | null
  aiNote: string | null
  indicators: EquityIndicators
}
