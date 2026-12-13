import { Check, Pencil, Trash2, TrendingDown } from 'lucide-react'
import { useState } from 'react'
import { Button } from '@/components/ui/Button'
import { cn } from '@/lib/cn'
import { formatMoney } from '@/lib/format'
import { useDeleteShoppingItem, usePatchShoppingItem, useProductPrices } from '../hooks'
import { PRICING_UNITS, type PricingUnit, type ShoppingListItem } from '../types'
import {
  formatQuantity,
  formatUnitPrice,
  PRICING_UNIT_META,
  productSubtitle,
  round2,
  round4,
} from '../units'

interface ShoppingItemRowProps {
  listId: string
  currency: string
  item: ShoppingListItem
  currentStoreId: string
  readOnly?: boolean
}

export function ShoppingItemRow({
  listId,
  currency,
  item,
  currentStoreId,
  readOnly = false,
}: ShoppingItemRowProps) {
  const patch = usePatchShoppingItem(listId)
  const remove = useDeleteShoppingItem(listId)
  const prices = useProductPrices(item.product.id, currency)
  const [editing, setEditing] = useState(false)
  const [unit, setUnit] = useState<PricingUnit>(item.unit)
  const [quantity, setQuantity] = useState(String(item.quantity))
  const [unitPrice, setUnitPrice] = useState(item.unitPrice !== null ? String(item.unitPrice) : '')
  const [totalPrice, setTotalPrice] = useState(item.totalPrice !== null ? String(item.totalPrice) : '')
  const [notes, setNotes] = useState(item.notes ?? '')

  const subtitle = productSubtitle(item.product)
  const cheapest = prices.data?.stores[0]
  const showCheaperHint =
    cheapest && cheapest.store.id !== currentStoreId && cheapest.latestNormalizedPrice > 0

  const startEdit = () => {
    setUnit(item.unit)
    setQuantity(String(item.quantity))
    setUnitPrice(item.unitPrice !== null ? String(item.unitPrice) : '')
    setTotalPrice(item.totalPrice !== null ? String(item.totalPrice) : '')
    setNotes(item.notes ?? '')
    setEditing(true)
  }

  const handleQtyChange = (val: string) => {
    setQuantity(val)
    const q = Number(val)
    const u = Number(unitPrice)
    if (q > 0 && unitPrice !== '' && !Number.isNaN(u)) {
      setTotalPrice(String(round2(q * u)))
    }
  }

  const handleUnitPriceChange = (val: string) => {
    setUnitPrice(val)
    const q = Number(quantity)
    const u = Number(val)
    if (val === '') setTotalPrice('')
    else if (q > 0 && !Number.isNaN(u)) setTotalPrice(String(round2(q * u)))
  }

  const handleTotalPriceChange = (val: string) => {
    setTotalPrice(val)
    const q = Number(quantity)
    const t = Number(val)
    if (val === '') setUnitPrice('')
    else if (q > 0 && !Number.isNaN(t)) setUnitPrice(String(round4(t / q)))
  }

  const saveEdit = () => {
    const q = Number(quantity)
    if (!(q > 0)) return
    const up = unitPrice.trim() === '' ? null : Number(unitPrice)
    const tp = totalPrice.trim() === '' ? null : Number(totalPrice)
    patch.mutate(
      {
        itemId: item.id,
        input: {
          unit,
          quantity: q,
          unitPrice: up !== null && !Number.isNaN(up) ? up : null,
          totalPrice: tp !== null && !Number.isNaN(tp) ? tp : null,
          notes: notes.trim() || null,
        },
      },
      { onSuccess: () => setEditing(false) },
    )
  }

  const togglePurchased = () => {
    if (readOnly) return
    patch.mutate({ itemId: item.id, input: { purchased: !item.purchased } })
  }

  if (editing) {
    return (
      <li className="bg-slate-50/80 px-4 py-3.5 sm:px-6 dark:bg-slate-800/40">
        <div className="mb-2 flex items-center justify-between">
          <div>
            <p className="font-medium">{item.product.name}</p>
            {subtitle && <p className="text-xs text-slate-500 dark:text-slate-400">{subtitle}</p>}
          </div>
        </div>
        <div className="grid grid-cols-2 gap-2.5 sm:grid-cols-4">
          <label className="block text-xs font-medium text-slate-600 dark:text-slate-300">
            Qty / Weight
            <input
              type="number"
              step="0.001"
              min="0.001"
              value={quantity}
              onChange={(e) => handleQtyChange(e.target.value)}
              className="mt-1 w-full rounded-lg border border-slate-200 bg-white px-2.5 py-1.5 text-sm tabular-nums dark:border-slate-700 dark:bg-slate-900"
            />
          </label>
          <label className="block text-xs font-medium text-slate-600 dark:text-slate-300">
            Unit
            <select
              value={unit}
              onChange={(e) => setUnit(e.target.value as PricingUnit)}
              className="mt-1 w-full rounded-lg border border-slate-200 bg-white px-2.5 py-1.5 text-sm dark:border-slate-700 dark:bg-slate-900"
            >
              {PRICING_UNITS.map((u) => (
                <option key={u} value={u}>
                  {PRICING_UNIT_META[u].short}
                </option>
              ))}
            </select>
          </label>
          <label className="block text-xs font-medium text-slate-600 dark:text-slate-300">
            Price / {PRICING_UNIT_META[unit].short} ({currency})
            <input
              type="number"
              step="0.0001"
              min="0"
              placeholder="0.00"
              value={unitPrice}
              onChange={(e) => handleUnitPriceChange(e.target.value)}
              className="mt-1 w-full rounded-lg border border-slate-200 bg-white px-2.5 py-1.5 text-sm tabular-nums dark:border-slate-700 dark:bg-slate-900"
            />
          </label>
          <label className="block text-xs font-medium text-slate-600 dark:text-slate-300">
            Total ({currency})
            <input
              type="number"
              step="0.01"
              min="0"
              placeholder="0.00"
              value={totalPrice}
              onChange={(e) => handleTotalPriceChange(e.target.value)}
              className="mt-1 w-full rounded-lg border border-slate-200 bg-white px-2.5 py-1.5 text-sm tabular-nums dark:border-slate-700 dark:bg-slate-900"
            />
          </label>
        </div>
        <div className="mt-2.5 flex flex-wrap items-center gap-2">
          <input
            type="text"
            value={notes}
            onChange={(e) => setNotes(e.target.value)}
            placeholder="Optional note (e.g. ripe, on sale)"
            className="min-w-44 flex-1 rounded-lg border border-slate-200 bg-white px-2.5 py-1.5 text-sm dark:border-slate-700 dark:bg-slate-900"
          />
          <Button type="button" variant="secondary" className="h-8 px-3 text-xs" onClick={() => setEditing(false)}>
            Cancel
          </Button>
          <Button type="button" className="h-8 px-3 text-xs" loading={patch.isPending} onClick={saveEdit}>
            Save
          </Button>
        </div>
        {patch.isError && <p className="mt-1.5 text-xs text-rose-500">{patch.error.message}</p>}
      </li>
    )
  }

  return (
    <li className="flex items-start gap-3 px-4 py-3.5 transition-colors hover:bg-slate-50/70 sm:px-6 dark:hover:bg-slate-800/30">
      <button
        type="button"
        onClick={togglePurchased}
        disabled={readOnly || patch.isPending}
        aria-label={item.purchased ? `Uncheck ${item.product.name}` : `Mark ${item.product.name} purchased`}
        className={cn(
          'mt-0.5 flex size-5 shrink-0 items-center justify-center rounded-md border transition-colors',
          item.purchased
            ? 'border-brand-600 bg-brand-600 text-white dark:border-brand-500 dark:bg-brand-500'
            : 'border-slate-300 bg-white hover:border-brand-500 dark:border-slate-600 dark:bg-slate-900',
        )}
      >
        {item.purchased && <Check className="size-3.5" strokeWidth={3} />}
      </button>

      <div className="min-w-0 flex-1">
        <div className="flex flex-wrap items-baseline gap-x-2 gap-y-0.5">
          <span
            className={cn(
              'font-medium',
              item.purchased && 'text-slate-500 line-through dark:text-slate-400',
            )}
          >
            {item.product.name}
          </span>
          <span className="rounded-md bg-slate-100 px-1.5 py-0.5 text-xs font-medium text-slate-600 tabular-nums dark:bg-slate-800 dark:text-slate-300">
            {formatQuantity(item.quantity, item.unit)}
          </span>
        </div>
        {subtitle && <p className="text-xs text-slate-500 dark:text-slate-400">{subtitle}</p>}
        {item.notes && <p className="mt-0.5 text-xs italic text-slate-500 dark:text-slate-400">{item.notes}</p>}
        {showCheaperHint && (
          <p className="mt-1 inline-flex items-center gap-1 text-xs text-emerald-700 dark:text-emerald-400">
            <TrendingDown className="size-3.5" />
            Cheapest at {cheapest.store.name}:{' '}
            {formatUnitPrice(cheapest.latestNormalizedPrice, currency, prices.data!.normalizedUnit)}
          </p>
        )}
      </div>

      <div className="flex shrink-0 items-center gap-2">
        <div className="text-right tabular-nums">
          {item.totalPrice !== null ? (
            <>
              <p className="font-semibold">{formatMoney(item.totalPrice, currency)}</p>
              {item.unitPrice !== null && (
                <p className="text-xs text-slate-500 dark:text-slate-400">
                  {formatUnitPrice(item.unitPrice, currency, PRICING_UNIT_META[item.unit].short)}
                </p>
              )}
            </>
          ) : (
            <button
              type="button"
              onClick={startEdit}
              className="rounded-md border border-dashed border-slate-300 px-2 py-1 text-xs font-medium text-slate-500 hover:border-brand-500 hover:text-brand-600 dark:border-slate-700 dark:text-slate-400"
            >
              + Enter price
            </button>
          )}
        </div>
        <button
          type="button"
          onClick={startEdit}
          aria-label={`Edit ${item.product.name}`}
          className="rounded-lg p-1.5 text-slate-400 hover:bg-slate-100 hover:text-slate-700 dark:hover:bg-slate-800 dark:hover:text-slate-200"
        >
          <Pencil className="size-4" />
        </button>
        <button
          type="button"
          onClick={() => remove.mutate(item.id)}
          disabled={remove.isPending}
          aria-label={`Remove ${item.product.name}`}
          className="rounded-lg p-1.5 text-slate-400 hover:bg-rose-50 hover:text-rose-600 dark:hover:bg-rose-950/40 dark:hover:text-rose-400"
        >
          <Trash2 className="size-4" />
        </button>
      </div>
    </li>
  )
}
