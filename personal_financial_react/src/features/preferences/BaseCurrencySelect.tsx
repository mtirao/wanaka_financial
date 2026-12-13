import { ChevronDown } from 'lucide-react'
import { CURRENCIES } from '@/features/assets/categories'
import { useBaseCurrency, useUpdatePreferences } from './hooks'

/** Compact "Show in: USD" picker that sets the user's base currency. */
export function BaseCurrencySelect() {
  const baseCurrency = useBaseCurrency()
  const update = useUpdatePreferences()

  return (
    <label className="inline-flex h-10 items-center gap-2 rounded-xl border border-slate-200 bg-white pl-3 text-sm shadow-sm dark:border-slate-800 dark:bg-slate-900">
      <span className="text-slate-500 dark:text-slate-400">Show in</span>
      <span className="relative">
        <select
          value={baseCurrency}
          onChange={(event) => update.mutate({ baseCurrency: event.target.value })}
          aria-label="Base currency"
          className="h-10 cursor-pointer appearance-none rounded-r-xl bg-transparent pl-1 pr-8 font-semibold text-slate-900 focus:outline-none focus-visible:ring-2 focus-visible:ring-brand-500 dark:text-white"
        >
          {CURRENCIES.map((code) => (
            <option key={code} value={code}>
              {code}
            </option>
          ))}
        </select>
        <ChevronDown
          className="pointer-events-none absolute right-3 top-1/2 size-4 -translate-y-1/2 text-slate-400"
          aria-hidden
        />
      </span>
    </label>
  )
}
