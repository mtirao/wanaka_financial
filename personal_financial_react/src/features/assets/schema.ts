import { z } from 'zod'
import { todayIso } from '@/lib/format'
import { ASSET_CATEGORIES, ASSET_KINDS } from './types'

const name = z.string().trim().min(1, 'Give it a name').max(80, 'Keep it under 80 characters')
const category = z.enum(ASSET_CATEGORIES, { error: 'Pick a category' })
const notes = z.string().trim().max(500, 'Keep it under 500 characters')

const quantityText = z
  .string()
  .trim()
  .refine((raw) => {
    if (raw === '') return true
    if (!/^\d+(\.\d{1,6})?$/.test(raw)) return false
    const num = Number(raw)
    return Number.isFinite(num) && num > 0 && num <= 1e12
  }, 'Enter a positive number (up to 6 decimals)')

const value = z
  .number({ error: 'Enter a value' })
  .min(0, 'Can’t be negative')
  .max(1e15, 'That value is too large')

const valuedAt = z
  .string()
  .regex(/^\d{4}-\d{2}-\d{2}$/, 'Pick a date')
  .refine((date) => date <= todayIso(), 'Date can’t be in the future')

export const createAssetSchema = z.object({
  kind: z.enum(ASSET_KINDS),
  name,
  category,
  currency: z.string().length(3, 'Pick a currency'),
  notes,
  quantity: quantityText,
  value,
  valuedAt,
})
export type CreateAssetFormValues = z.infer<typeof createAssetSchema>

export const updateAssetSchema = z.object({ name, category, notes, quantity: quantityText })
export type UpdateAssetFormValues = z.infer<typeof updateAssetSchema>

export const valuationSchema = z.object({ value, valuedAt, note: notes })
export type ValuationFormValues = z.infer<typeof valuationSchema>

/** Empty optional text → null for the API. */
export const emptyToNull = (text: string) => (text.trim() === '' ? null : text.trim())

/** Optional share quantity string → positive number for equity assets, else null. */
export const quantityToApi = (raw: string, cat: string): number | null => {
  if (cat !== 'equity') return null
  const trimmed = raw.trim()
  return trimmed === '' ? null : Number(trimmed)
}

/** Human-readable share count (e.g. "10 shares", "1 share", "2.5 shares"). */
export const formatShares = (qty: number): string => {
  const formatted = new Intl.NumberFormat(undefined, { maximumFractionDigits: 6 }).format(qty)
  return `${formatted} ${qty === 1 ? 'share' : 'shares'}`
}

/** True when an asset has a valid positive numeric share quantity (guards against null/undefined). */
export const hasQuantity = (qty: number | null | undefined): qty is number =>
  typeof qty === 'number' && Number.isFinite(qty) && qty > 0

/** Multiplier for position totals: equity quantity when set, otherwise 1. */
export const assetMultiplier = (asset: {
  category: string
  quantity?: number | null
}): number => (asset.category === 'equity' && hasQuantity(asset.quantity) ? asset.quantity : 1)

/** Total value for an asset (unit valuation × quantity for equity assets, rounded to 2 decimals). */
export const assetTotalValue = (
  asset: { category: string; quantity?: number | null },
  unitValue: number,
): number => {
  const mult = assetMultiplier(asset)
  return mult === 1 ? unitValue : Math.round((unitValue * mult + Number.EPSILON) * 100) / 100
}

export const assetCurrentTotal = (asset: {
  category: string
  quantity?: number | null
  currentValue: number
}): number => assetTotalValue(asset, asset.currentValue)

export const assetPreviousTotal = (asset: {
  category: string
  quantity?: number | null
  previousValue: number | null
}): number | null =>
  asset.previousValue === null ? null : assetTotalValue(asset, asset.previousValue)
