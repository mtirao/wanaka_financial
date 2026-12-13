import { formatMoney } from '@/lib/format'
import type { PricingUnit, Product } from './types'

export const PRICING_UNIT_META: Record<PricingUnit, { label: string; short: string; isWeight: boolean }> = {
  unit: { label: 'Unit / Each', short: 'unit', isWeight: false },
  kg: { label: 'Kilogram (kg)', short: 'kg', isWeight: true },
  g: { label: 'Gram (g)', short: 'g', isWeight: true },
  lb: { label: 'Pound (lb)', short: 'lb', isWeight: true },
  oz: { label: 'Ounce (oz)', short: 'oz', isWeight: true },
}

export function isWeightUnit(unit: PricingUnit): boolean {
  return PRICING_UNIT_META[unit].isWeight
}

export function toKgFactor(unit: PricingUnit): number | null {
  switch (unit) {
    case 'unit':
      return null
    case 'kg':
      return 1
    case 'g':
      return 0.001
    case 'lb':
      return 0.45359237
    case 'oz':
      return 0.028349523125
  }
}

export function productSubtitle(product: Pick<Product, 'brand' | 'presentation'>): string | null {
  const parts = [product.brand, product.presentation].filter((p): p is string => Boolean(p))
  return parts.length > 0 ? parts.join(' · ') : null
}

export function formatUnitPrice(amount: number, currency: string, unit: string): string {
  return `${formatMoney(amount, currency)} / ${unit}`
}

export function formatQuantity(quantity: number, unit: PricingUnit): string {
  const formatted = Number.isInteger(quantity) ? String(quantity) : quantity.toFixed(3).replace(/\.?0+$/, '')
  return `${formatted} ${PRICING_UNIT_META[unit].short}`
}

export function round2(value: number): number {
  return Math.round(value * 100) / 100
}

export function round4(value: number): number {
  return Math.round(value * 10000) / 10000
}
