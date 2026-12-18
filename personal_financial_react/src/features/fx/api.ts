import { http, request } from '@/lib/http'
import { todayIso } from '@/lib/format'
import { isMockApi, mockDelay } from '@/lib/mock'

export interface FxRates {
  base: string
  /** Date the rates refer to (YYYY-MM-DD). */
  asOf: string
  /** Human-readable provider name, shown next to converted totals. */
  source: string
  /** Units of each currency per 1 unit of `base` (rates[base] === 1). */
  rates: Record<string, number>
}

/**
 * Backend contract — wanaka_personal_financial fetches live USD-anchored rates
 * (cached with multi-provider & offline fallback) and re-bases them to `?base=`:
 *   GET /fx/rates?base=USD   -> 200 FxRates
 */
export interface FxApi {
  getRates(base: string): Promise<FxRates>
}

const httpFxApi: FxApi = {
  getRates: (base) => request(http.get<FxRates>('/fx/rates', { params: { base } })),
}

/** Fixed sample rates (units per 1 USD) — for UI development only, not real market data. */
const SAMPLE_PER_USD: Record<string, number> = {
  USD: 1,
  EUR: 0.92,
  GBP: 0.79,
  ARS: 1050,
  BRL: 5.4,
  MXN: 18.5,
  CAD: 1.38,
  AUD: 1.52,
  CHF: 0.88,
  JPY: 150,
}

/** Also used by the mock net-worth endpoint. */
export function sampleRates(base: string): FxRates {
  const perUsd = SAMPLE_PER_USD[base]
  const rates = Object.fromEntries(
    perUsd ? Object.entries(SAMPLE_PER_USD).map(([code, rate]) => [code, rate / perUsd]) : [],
  )
  return { base, asOf: todayIso(), source: 'Sample rates (mock)', rates }
}

const mockFxApi: FxApi = {
  async getRates(base) {
    await mockDelay(150)
    return sampleRates(base)
  },
}

export const fxApi: FxApi = isMockApi ? mockFxApi : httpFxApi

/** Converts `amount` in `from` into the rates' base currency; null when no rate is known. */
export function convert(amount: number, from: string, fx: FxRates): number | null {
  if (from === fx.base) return amount
  const rate = fx.rates[from]
  return rate ? amount / rate : null
}
