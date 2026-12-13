import { ArrowDownRight, ArrowUpRight, Minus } from 'lucide-react'
import { cn } from '@/lib/cn'
import { formatMoney, formatPercent } from '@/lib/format'
import { CATEGORY_META } from '../categories'
import type { AssetCategory } from '../types'

export function AssetIcon({ category, size = 'md' }: { category: AssetCategory; size?: 'md' | 'lg' }) {
  const Icon = CATEGORY_META[category].icon
  return (
    <div
      className={cn(
        'flex shrink-0 items-center justify-center rounded-xl bg-slate-100 text-slate-600 dark:bg-slate-800 dark:text-slate-300',
        size === 'lg' ? 'size-14 rounded-2xl' : 'size-10',
      )}
    >
      <Icon className={size === 'lg' ? 'size-7' : 'size-5'} aria-hidden />
    </div>
  )
}

/**
 * Change vs. a previous value. Arrow + sign carry the direction; color says whether it's good
 * (`positiveIsGood={false}` for debts, where going down is good).
 */
export function ChangeBadge({
  current,
  previous,
  currency,
  showAmount = false,
  positiveIsGood = true,
}: {
  current: number
  previous: number | null
  currency: string
  showAmount?: boolean
  positiveIsGood?: boolean
}) {
  if (previous === null) {
    return <span className="text-xs text-slate-400 dark:text-slate-500">First value</span>
  }

  const delta = current - previous
  const Icon = delta > 0 ? ArrowUpRight : delta < 0 ? ArrowDownRight : Minus
  const percent = previous !== 0 ? formatPercent(delta / Math.abs(previous)) : null
  const good = positiveIsGood ? delta > 0 : delta < 0

  return (
    <span
      className={cn(
        'inline-flex items-center gap-0.5 rounded-full px-2 py-0.5 text-xs font-medium',
        delta !== 0 &&
          good &&
          'bg-emerald-50 text-emerald-700 dark:bg-emerald-950/50 dark:text-emerald-300',
        delta !== 0 && !good && 'bg-rose-50 text-rose-700 dark:bg-rose-950/50 dark:text-rose-300',
        delta === 0 && 'bg-slate-100 text-slate-600 dark:bg-slate-800 dark:text-slate-300',
      )}
    >
      <Icon className="size-3.5" aria-hidden />
      {showAmount && formatMoney(delta, currency, { signed: true })}
      {showAmount && percent && ' · '}
      {percent ?? (!showAmount && formatMoney(delta, currency, { signed: true }))}
    </span>
  )
}
