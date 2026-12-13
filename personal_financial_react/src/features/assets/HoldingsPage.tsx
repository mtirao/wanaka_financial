import { CalendarClock, ChevronRight, CreditCard, Layers, Plus, Wallet } from 'lucide-react'
import { useMemo, useState, type ReactNode } from 'react'
import { Link } from 'react-router-dom'
import { Button } from '@/components/ui/Button'
import { Card } from '@/components/ui/Card'
import { EmptyState, ErrorState, PageLoader } from '@/components/ui/PageStates'
import { convert, type FxRates } from '@/features/fx/api'
import { useFxRates } from '@/features/fx/hooks'
import { BaseCurrencySelect } from '@/features/preferences/BaseCurrencySelect'
import { useBaseCurrency } from '@/features/preferences/hooks'
import { formatDate, formatMoney } from '@/lib/format'
import { CATEGORY_META, KIND_TEXT } from './categories'
import { AssetIcon, ChangeBadge } from './components/AssetBits'
import { CreateAssetDialog } from './components/AssetDialogs'
import { useAssetsOfKind } from './hooks'
import { assetCurrentTotal, assetPreviousTotal, formatShares, hasQuantity } from './schema'
import type { Asset, AssetKind } from './types'
import { useRequireInvestorProfile } from '@/features/investor-profile/gate'

/** List page for one kind: `/assets` (what you own) or `/debts` (what you owe). */
export function HoldingsPage({ kind }: { kind: AssetKind }) {
  const text = KIND_TEXT[kind]
  const { data: items, isPending, isError, error, refetch } = useAssetsOfKind(kind)
  const baseCurrency = useBaseCurrency()
  const fx = useFxRates(baseCurrency)
  const [creating, setCreating] = useState(false)
  const guard = useRequireInvestorProfile()

  const addButton = (
    <Button onClick={() => guard(() => setCreating(true))}>
      <Plus className="size-4" /> Add {text.singular}
    </Button>
  )

  let content: ReactNode
  if (isPending) content = <PageLoader />
  else if (isError) content = <ErrorState message={error.message} onRetry={() => refetch()} />
  else if (items.length === 0)
    content = (
      <EmptyState
        icon={kind === 'asset' ? <Wallet className="size-7" /> : <CreditCard className="size-7" />}
        title={`No ${text.plural} yet`}
        description={
          kind === 'asset'
            ? 'Add what you own — cash, bank accounts, stocks, crypto, property, vehicles — and keep their value up to date over time.'
            : 'Add what you owe — mortgage, loans, credit cards — and update the balance as you pay it down.'
        }
        action={addButton}
      />
    )
  else
    content = (
      <div className="space-y-6">
        <SummaryTiles kind={kind} items={items} fx={fx.data} baseCurrency={baseCurrency} />
        <ItemList kind={kind} items={items} fx={fx.data} />
      </div>
    )

  return (
    <>
      <div className="mb-8 flex flex-wrap items-end justify-between gap-4">
        <div>
          <h1 className="text-2xl font-bold tracking-tight sm:text-3xl">Your {text.plural}</h1>
          <p className="mt-1 text-sm text-slate-500 dark:text-slate-400">
            {kind === 'asset'
              ? 'Everything you own and what it’s worth.'
              : 'Everything you owe and how much is left.'}
          </p>
        </div>
        {items && items.length > 0 && (
          <div className="flex flex-wrap gap-3">
            <BaseCurrencySelect />
            {addButton}
          </div>
        )}
      </div>

      {content}

      <CreateAssetDialog kind={kind} open={creating} onClose={() => setCreating(false)} />
    </>
  )
}

function SummaryTiles({
  kind,
  items,
  fx,
  baseCurrency,
}: {
  kind: AssetKind
  items: Asset[]
  fx: FxRates | undefined
  baseCurrency: string
}) {
  const { total, missing } = useMemo(() => {
    let sum = 0
    const missingRates = new Set<string>()
    for (const item of items) {
      const converted = fx ? convert(assetCurrentTotal(item), item.currency, fx) : null
      if (converted === null) missingRates.add(item.currency)
      else sum += converted
    }
    return { total: sum, missing: [...missingRates] }
  }, [items, fx])

  const latest = items.reduce((a, b) => (b.currentValueDate > a.currentValueDate ? b : a))
  const categoryCount = new Set(items.map((a) => a.category)).size
  const mixedCurrencies = items.some((item) => item.currency !== baseCurrency)

  return (
    <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
      <Card className="relative overflow-hidden p-5 sm:col-span-2 lg:col-span-1">
        <div className="pointer-events-none absolute -right-10 -top-10 size-32 rounded-full bg-gradient-to-br from-brand-500/20 to-sky-500/20 blur-2xl" />
        <TileLabel icon={<Wallet className="size-4" />}>
          {kind === 'asset' ? 'Total value' : 'Total owed'}
        </TileLabel>
        <p className="mt-2 text-3xl font-semibold tracking-tight tabular-nums">
          {fx ? formatMoney(total, baseCurrency) : '—'}
        </p>
        <p className="relative mt-1 text-xs text-slate-500 dark:text-slate-400">
          {missing.length > 0
            ? `Excludes ${missing.join(', ')} (no exchange rate)`
            : mixedCurrencies && fx
              ? `Converted to ${baseCurrency} · ${fx.source}`
              : `In ${baseCurrency}`}
        </p>
      </Card>
      <Card className="p-5">
        <TileLabel icon={<Layers className="size-4" />}>{KIND_TEXT[kind].title}</TileLabel>
        <p className="mt-2 text-3xl font-semibold tracking-tight">{items.length}</p>
        <p className="mt-1 text-sm text-slate-500 dark:text-slate-400">
          across {categoryCount} {categoryCount === 1 ? 'category' : 'categories'}
        </p>
      </Card>
      <Card className="p-5">
        <TileLabel icon={<CalendarClock className="size-4" />}>Last update</TileLabel>
        <p className="mt-2 text-3xl font-semibold tracking-tight">
          {formatDate(latest.currentValueDate)}
        </p>
        <p className="mt-1 truncate text-sm text-slate-500 dark:text-slate-400">{latest.name}</p>
      </Card>
    </div>
  )
}

function TileLabel({ icon, children }: { icon: ReactNode; children: ReactNode }) {
  return (
    <p className="relative flex items-center gap-2 text-sm font-medium text-slate-500 dark:text-slate-400">
      {icon}
      {children}
    </p>
  )
}

function ItemList({ kind, items, fx }: { kind: AssetKind; items: Asset[]; fx: FxRates | undefined }) {
  // Sort by value in the base currency so mixed currencies compare fairly.
  const sorted = useMemo(() => {
    const comparable = (item: Asset) => {
      const total = assetCurrentTotal(item)
      return (fx && convert(total, item.currency, fx)) ?? total
    }
    return [...items].sort((a, b) => comparable(b) - comparable(a) || a.name.localeCompare(b.name))
  }, [items, fx])

  return (
    <Card className="overflow-hidden">
      <ul className="divide-y divide-slate-100 dark:divide-slate-800">
        {sorted.map((item) => {
          const totalCurrent = assetCurrentTotal(item)
          const totalPrevious = assetPreviousTotal(item)
          const converted =
            fx && item.currency !== fx.base ? convert(totalCurrent, item.currency, fx) : null
          return (
            <li key={item.id}>
              <Link
                to={`${KIND_TEXT[kind].listPath}/${item.id}`}
                className="group flex items-center gap-4 px-4 py-4 transition-colors hover:bg-slate-50 focus-visible:bg-slate-50 focus-visible:outline-none sm:px-5 dark:hover:bg-slate-800/50 dark:focus-visible:bg-slate-800/50"
              >
                <AssetIcon category={item.category} />
                <div className="min-w-0 flex-1">
                  <p className="truncate font-medium">{item.name}</p>
                  <p className="truncate text-sm text-slate-500 dark:text-slate-400">
                    {CATEGORY_META[item.category].label}
                    {hasQuantity(item.quantity) && <> · {formatShares(item.quantity)}</>}
                    {converted !== null && fx && <> · ≈ {formatMoney(converted, fx.base)}</>}
                  </p>
                </div>
                <div className="text-right">
                  <p className="font-semibold tabular-nums">
                    {formatMoney(totalCurrent, item.currency)}
                  </p>
                  <div className="mt-0.5 flex items-center justify-end gap-2">
                    <span className="hidden text-xs text-slate-400 sm:inline dark:text-slate-500">
                      as of {formatDate(item.currentValueDate)}
                    </span>
                    <ChangeBadge
                      current={totalCurrent}
                      previous={totalPrevious}
                      currency={item.currency}
                      positiveIsGood={kind === 'asset'}
                    />
                  </div>
                </div>
                <ChevronRight className="size-4 shrink-0 text-slate-300 transition-transform group-hover:translate-x-0.5 dark:text-slate-600" />
              </Link>
            </li>
          )
        })}
      </ul>
    </Card>
  )
}
