import { ArrowRight, CreditCard, Info, Plus, Receipt, Scale, TriangleAlert, Wallet } from 'lucide-react'
import { useMemo, useState, type ReactNode } from 'react'
import { Link } from 'react-router-dom'
import { LineChart } from '@/components/charts/LineChart'
import { Button } from '@/components/ui/Button'
import { Card } from '@/components/ui/Card'
import { EmptyState, ErrorState, PageLoader } from '@/components/ui/PageStates'
import { CATEGORY_META } from '@/features/assets/categories'
import { AssetIcon, ChangeBadge } from '@/features/assets/components/AssetBits'
import { CreateAssetDialog } from '@/features/assets/components/AssetDialogs'
import type { AssetKind } from '@/features/assets/types'
import { BaseCurrencySelect } from '@/features/preferences/BaseCurrencySelect'
import { useBaseCurrency } from '@/features/preferences/hooks'
import { cn } from '@/lib/cn'
import { formatDate, formatMoney, monthsAgoIso } from '@/lib/format'
import type { CategoryTotal, NetWorthPoint, NetWorthSummary } from './api'
import { useNetWorth } from './hooks'
import { useRequireInvestorProfile } from '@/features/investor-profile/gate'

const RANGES = [
  { key: '3m', label: '3M', months: 3 },
  { key: '1y', label: '1Y', months: 12 },
  { key: 'all', label: 'All', months: null },
] as const
type RangeKey = (typeof RANGES)[number]['key']

/**
 * Points inside the range. The value carried into the range (latest point before the cutoff)
 * becomes its first point, so the line starts where net worth actually stood on that date.
 */
function sliceHistory(history: NetWorthPoint[], range: RangeKey) {
  const months = RANGES.find((r) => r.key === range)?.months
  if (!months) return history
  const cutoff = monthsAgoIso(months)
  const before = history.filter((p) => p.date < cutoff).at(-1)
  const inside = history.filter((p) => p.date >= cutoff)
  // A point exactly on the cutoff already states the value there; don't add a duplicate date.
  return before && inside[0]?.date !== cutoff ? [{ ...before, date: cutoff }, ...inside] : inside
}

export function OverviewPage() {
  const currency = useBaseCurrency()
  const { data, isPending, isError, error, refetch } = useNetWorth(currency)
  const [creating, setCreating] = useState<AssetKind | null>(null)
  const guard = useRequireInvestorProfile()

  let content: ReactNode
  if (isPending) content = <PageLoader />
  else if (isError) content = <ErrorState message={error.message} onRetry={() => refetch()} />
  else if (data.assetCount + data.liabilityCount + data.expenseCount + data.missingRates.length === 0)
    content = (
      <EmptyState
        icon={<Scale className="size-7" />}
        title="Let’s work out your net worth"
        description="Add what you own, what you owe, and your expenses. Your net worth is assets minus debts and expenses — and you’ll see it change over time."
        action={
          <div className="flex flex-wrap justify-center gap-3">
            <Button onClick={() => guard(() => setCreating('asset'))}>
              <Plus className="size-4" /> Add an asset
            </Button>
            <Button variant="secondary" onClick={() => guard(() => setCreating('liability'))}>
              <Plus className="size-4" /> Add a debt
            </Button>
          </div>
        }
      />
    )
  else content = <Overview summary={data} />

  return (
    <>
      <div className="mb-8 flex flex-wrap items-end justify-between gap-4">
        <div>
          <h1 className="text-2xl font-bold tracking-tight sm:text-3xl">Overview</h1>
          <p className="mt-1 text-sm text-slate-500 dark:text-slate-400">
            What you own minus debts and expenses.
          </p>
        </div>
        <BaseCurrencySelect />
      </div>

      {content}

      {creating && <CreateAssetDialog kind={creating} open onClose={() => setCreating(null)} />}
    </>
  )
}

function Overview({ summary }: { summary: NetWorthSummary }) {
  const [range, setRange] = useState<RangeKey>('all')
  const points = useMemo(() => sliceHistory(summary.history, range), [summary.history, range])
  const first = points[0]
  const last = points.at(-1)

  const assetRows = summary.byCategory.filter((c) => c.kind === 'asset')
  const debtRows = summary.byCategory.filter((c) => c.kind === 'liability')

  return (
    <div className="space-y-6">
      {summary.missingRates.length > 0 && (
        <div
          role="status"
          className="flex items-start gap-3 rounded-xl border border-amber-200 bg-amber-50 p-3.5 text-sm text-amber-800 dark:border-amber-900/60 dark:bg-amber-950/40 dark:text-amber-200"
        >
          <TriangleAlert className="mt-0.5 size-4 shrink-0" aria-hidden />
          <span>
            <strong className="font-semibold">Some items aren’t counted.</strong> There’s no exchange
            rate from {summary.missingRates.join(', ')} to {summary.currency}.
          </span>
        </div>
      )}

      {/* Net worth + history */}
      <Card className="p-5 sm:p-6">
        <div className="flex flex-wrap items-start justify-between gap-4">
          <div>
            <p className="text-sm font-medium text-slate-500 dark:text-slate-400">Net worth</p>
            <p className="mt-1 text-4xl font-semibold tracking-tight tabular-nums">
              {formatMoney(summary.netWorth, summary.currency)}
            </p>
            {first && last && points.length > 1 ? (
              <p className="mt-2 flex flex-wrap items-center gap-2 text-sm text-slate-500 dark:text-slate-400">
                <ChangeBadge
                  current={last.netWorth}
                  previous={first.netWorth}
                  currency={summary.currency}
                  showAmount
                />
                since {formatDate(first.date)}
              </p>
            ) : (
              summary.asOf && (
                <p className="mt-1 text-sm text-slate-500 dark:text-slate-400">
                  as of {formatDate(summary.asOf)}
                </p>
              )
            )}
          </div>
          <div
            role="group"
            aria-label="Time range"
            className="inline-flex rounded-xl bg-slate-100 p-1 dark:bg-slate-800"
          >
            {RANGES.map((r) => (
              <button
                key={r.key}
                type="button"
                aria-pressed={range === r.key}
                onClick={() => setRange(r.key)}
                className={cn(
                  'rounded-lg px-3 py-1.5 text-xs font-semibold transition-colors',
                  range === r.key
                    ? 'bg-white text-slate-900 shadow-sm dark:bg-slate-900 dark:text-white'
                    : 'text-slate-500 hover:text-slate-900 dark:text-slate-400 dark:hover:text-white',
                )}
              >
                {r.label}
              </button>
            ))}
          </div>
        </div>

        <div className="mt-6">
          {points.length >= 2 ? (
            <LineChart
              points={points.map((p) => ({ date: p.date, value: p.netWorth }))}
              currency={summary.currency}
              label="Net worth"
            />
          ) : (
            <div className="flex h-40 items-center justify-center rounded-xl border border-dashed border-slate-200 px-6 text-center text-sm text-slate-500 dark:border-slate-800 dark:text-slate-400">
              {summary.history.length < 2
                ? 'Record assets, debts, or expenses on different dates to see your net worth change over time.'
                : 'No changes in this period. Try a longer range.'}
            </div>
          )}
        </div>
      </Card>

      {/* Totals */}
      <div className="grid gap-4 sm:grid-cols-3">
        <TotalTile
          to="/assets"
          icon={<Wallet className="size-4" />}
          label="Assets"
          value={formatMoney(summary.totalAssets, summary.currency)}
          detail={`${summary.assetCount} ${summary.assetCount === 1 ? 'item' : 'items'}`}
        />
        <TotalTile
          to="/debts"
          icon={<CreditCard className="size-4" />}
          label="Debts"
          value={formatMoney(summary.totalLiabilities, summary.currency)}
          detail={`${summary.liabilityCount} ${summary.liabilityCount === 1 ? 'item' : 'items'}`}
        />
        <TotalTile
          to="/expenses"
          icon={<Receipt className="size-4" />}
          label="Expenses"
          value={formatMoney(summary.totalExpenses, summary.currency)}
          detail={`${summary.expenseCount} ${summary.expenseCount === 1 ? 'expense' : 'expenses'}`}
        />
      </div>

      {/* Breakdown */}
      <div className="grid gap-6 lg:grid-cols-2">
        <Breakdown
          title="Assets by category"
          rows={assetRows}
          total={summary.totalAssets}
          currency={summary.currency}
          empty={{ text: 'No assets yet.', to: '/assets', cta: 'Add assets' }}
        />
        <Breakdown
          title="Debts by category"
          rows={debtRows}
          total={summary.totalLiabilities}
          currency={summary.currency}
          empty={{ text: 'No debts recorded.', to: '/debts', cta: 'Add debts' }}
        />
      </div>

      <p className="flex items-start gap-1.5 text-xs text-slate-500 dark:text-slate-400">
        <Info className="mt-px size-3.5 shrink-0" aria-hidden />
        Totals in {summary.currency}, converted with {summary.fx.source} from{' '}
        {formatDate(summary.fx.asOf)}. Past values use the closest recorded rate on or before each
        date.
      </p>
    </div>
  )
}

function TotalTile({
  to,
  icon,
  label,
  value,
  detail,
}: {
  to: string
  icon: ReactNode
  label: string
  value: string
  detail: string
}) {
  return (
    <Link to={to} className="group rounded-2xl focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-500">
      <Card className="p-5 transition-colors group-hover:border-slate-300 dark:group-hover:border-slate-700">
        <p className="flex items-center gap-2 text-sm font-medium text-slate-500 dark:text-slate-400">
          {icon}
          {label}
          <ArrowRight className="ml-auto size-4 text-slate-300 transition-transform group-hover:translate-x-0.5 dark:text-slate-600" />
        </p>
        <p className="mt-2 text-2xl font-semibold tracking-tight tabular-nums">{value}</p>
        <p className="mt-1 text-sm text-slate-500 dark:text-slate-400">{detail}</p>
      </Card>
    </Link>
  )
}

/** Category share as a list of thin single-hue bars (identity comes from the label, not color). */
function Breakdown({
  title,
  rows,
  total,
  currency,
  empty,
}: {
  title: string
  rows: CategoryTotal[]
  total: number
  currency: string
  empty: { text: string; to: string; cta: string }
}) {
  return (
    <Card className="p-5 sm:p-6">
      <h2 className="font-semibold">{title}</h2>
      {rows.length === 0 ? (
        <p className="mt-4 text-sm text-slate-500 dark:text-slate-400">
          {empty.text}{' '}
          <Link to={empty.to} className="font-medium text-brand-600 hover:text-brand-700 dark:text-brand-400">
            {empty.cta}
          </Link>
        </p>
      ) : (
        <ul className="mt-4 space-y-4">
          {rows.map((row) => {
            const share = total > 0 ? row.value / total : 0
            return (
              <li key={row.category} className="flex items-center gap-3">
                <AssetIcon category={row.category} />
                <div className="min-w-0 flex-1">
                  <div className="flex items-baseline justify-between gap-3 text-sm">
                    <span className="truncate font-medium">
                      {CATEGORY_META[row.category].label}
                      <span className="ml-1.5 font-normal text-slate-400 dark:text-slate-500">
                        {row.count}
                      </span>
                    </span>
                    <span className="shrink-0 tabular-nums">
                      {formatMoney(row.value, currency)}
                      <span className="ml-2 inline-block w-10 text-right text-slate-500 dark:text-slate-400">
                        {Math.round(share * 100)}%
                      </span>
                    </span>
                  </div>
                  <div className="mt-2 h-2 rounded-full bg-slate-100 dark:bg-slate-800">
                    <div
                      className="h-2 rounded-full bg-brand-600 dark:bg-brand-500"
                      style={{ width: `${Math.max(share * 100, share > 0 ? 2 : 0)}%` }}
                    />
                  </div>
                </div>
              </li>
            )
          })}
        </ul>
      )}
    </Card>
  )
}
