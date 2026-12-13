import { ApiError } from '@/lib/http'
import { mockDelay, newId } from '@/lib/mock'
import { requireCurrentMockProfile } from '@/features/investor-profile/mockStore'
import type { AssetsApi } from './api'
import type { Asset, Valuation } from './types'

/** In-browser stand-in for the backend's /assets endpoints, persisted in localStorage. */

type AssetRecord = Omit<Asset, 'currentValue' | 'currentValueDate' | 'previousValue'>

interface Db {
  assets: AssetRecord[]
  valuations: Valuation[]
}

const STORAGE_KEY = 'pf.mock.assets'

/** Also used by the mock net-worth endpoint. */
export function load(): Db {
  try {
    const raw = localStorage.getItem(STORAGE_KEY)
    if (raw) return JSON.parse(raw) as Db
  } catch {
    // fall through to an empty db
  }
  return { assets: [], valuations: [] }
}

function save(db: Db) {
  localStorage.setItem(STORAGE_KEY, JSON.stringify(db))
}

/** Newest valuedAt first; ties broken by creation time. */
export function newestFirst(valuations: Valuation[]) {
  return [...valuations].sort(
    (a, b) => b.valuedAt.localeCompare(a.valuedAt) || b.createdAt.localeCompare(a.createdAt),
  )
}

function valuationsOf(db: Db, assetId: string) {
  return newestFirst(db.valuations.filter((v) => v.assetId === assetId))
}

function toAsset(db: Db, record: AssetRecord): Asset {
  const [current, previous] = valuationsOf(db, record.id)
  return {
    ...record,
    kind: record.kind ?? 'asset', // records saved before debts existed
    quantity: record.quantity ?? null,
    currentValue: current?.value ?? 0,
    currentValueDate: current?.valuedAt ?? record.createdAt.slice(0, 10),
    previousValue: previous?.value ?? null,
  }
}

function findRecord(db: Db, id: string) {
  const record = db.assets.find((a) => a.id === id)
  if (!record) throw new ApiError('Asset not found', 404)
  return record
}

export function allAssets(db: Db) {
  return db.assets.map((record) => toAsset(db, record))
}

export const mockAssetsApi: AssetsApi = {
  async list() {
    await mockDelay()
    return allAssets(load())
  },

  async get(id) {
    await mockDelay()
    const db = load()
    return toAsset(db, findRecord(db, id))
  },

  async create({ value, valuedAt, ...details }) {
    await mockDelay(500)
    requireCurrentMockProfile()
    const db = load()
    const now = new Date().toISOString()
    const record: AssetRecord = { id: newId('ast'), ...details, createdAt: now, updatedAt: now }
    db.assets.push(record)
    db.valuations.push({
      id: newId('val'),
      assetId: record.id,
      value,
      valuedAt,
      note: 'Initial value',
      createdAt: now,
    })
    save(db)
    return toAsset(db, record)
  },

  async update(id, input) {
    await mockDelay(400)
    requireCurrentMockProfile()
    const db = load()
    const record = findRecord(db, id)
    Object.assign(record, input, { updatedAt: new Date().toISOString() })
    save(db)
    return toAsset(db, record)
  },

  async remove(id) {
    await mockDelay(400)
    const db = load()
    findRecord(db, id)
    db.assets = db.assets.filter((a) => a.id !== id)
    db.valuations = db.valuations.filter((v) => v.assetId !== id)
    save(db)
  },

  async listValuations(assetId) {
    await mockDelay()
    const db = load()
    findRecord(db, assetId)
    return valuationsOf(db, assetId)
  },

  async addValuation(assetId, input) {
    await mockDelay(400)
    requireCurrentMockProfile()
    const db = load()
    findRecord(db, assetId)
    const valuation: Valuation = {
      id: newId('val'),
      assetId,
      ...input,
      createdAt: new Date().toISOString(),
    }
    db.valuations.push(valuation)
    save(db)
    return valuation
  },

  async updateValuation(assetId, valuationId, input) {
    await mockDelay(400)
    requireCurrentMockProfile()
    const db = load()
    findRecord(db, assetId)
    const target = db.valuations.find((v) => v.assetId === assetId && v.id === valuationId)
    if (!target) throw new ApiError('Valuation not found', 404)
    Object.assign(target, input)
    save(db)
    return target
  },

  async removeValuation(assetId, valuationId) {
    await mockDelay(300)
    const db = load()
    findRecord(db, assetId)
    if (valuationsOf(db, assetId).length <= 1) {
      throw new ApiError('An asset needs at least one value. Delete the asset instead.', 409)
    }
    db.valuations = db.valuations.filter((v) => v.id !== valuationId)
    save(db)
  },

  async analyzeEquity(ticker, ai = true) {
    await mockDelay(600)
    const symbol = ticker.trim().toUpperCase()
    if (!symbol) throw new ApiError('Ticker is required', 400, 'INVALID_TICKER')
    const close = 195.25
    return {
      ticker: symbol,
      signal: 'BUY',
      score: 2,
      emoji: '🟢',
      reasons: [
        'RSI 28.4 — oversold (< 30)',
        'MACD histogram +0.4120 — bullish momentum',
        'Close 195.25 > SMA50 189.40 (uptrend)',
      ],
      aiSummary: ai
        ? `${symbol} currently flashes a bullish technical setup with an oversold RSI and positive MACD momentum above its 50-day moving average. Watch for short-term volatility around earnings or macro releases.`
        : null,
      aiNote: null,
      indicators: {
        close,
        volume: 48_200_000,
        rsi: 28.4,
        macdHistogram: 0.412,
        macdLine: 1.15,
        macdSignal: 0.738,
        bbUpper: 204.1,
        bbLower: 184.5,
        bbPctB: 0.55,
        sma50: 189.4,
        sma200: 178.9,
        volumeAvg20d: 41_000_000,
        volumeSpike: false,
      },
    }
  },
}
