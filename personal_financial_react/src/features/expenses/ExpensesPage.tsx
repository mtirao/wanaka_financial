import { CalendarRange, ChevronLeft, ChevronRight, Plus, Receipt, ShoppingCart, Tags, TrendingUp } from 'lucide-react'
import { useMemo, useState, type ReactNode } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { BarChart } from '@/components/charts/BarChart'
import { Button } from '@/components/ui/Button'
import { Card } from '@/components/ui/Card'
import { ErrorState, PageLoader } from '@/components/ui/PageStates'
import { ChangeBadge } from '@/features/assets/components/AssetBits'
import { convert, type FxRates } from '@/features/fx/api'
import { useFxRates } from '@/features/fx/hooks'
import { BaseCurrencySelect } from '@/features/preferences/BaseCurrencySelect'
import { useBaseCurrency } from '@/features/preferences/hooks'
import { cn } from '@/lib/cn'
import { formatDate, formatMoney, parseIsoDate, todayIso } from '@/lib/format'
import { EXPENSE_CATEGORY_META } from './categories'
import { ExpenseDialog } from './components/ExpenseDialog'
import { useExpenses } from './hooks'
import { addMonths, daysInMonth, firstDay, formatMonth, lastDay, monthOf } from './month'
import type { Expense, ExpenseCategory } from './types'
import { useRequireInvestorProfile } from '@/features/investor-profile/gate'

type DialogState = { mode: 'create' } | { mode: 'edit'; expense: Expense } | null

/** The month in `?month=YYYY-MM`, clamped to the current month. */
function useSelectedMonth() {
  const [params, setParams] = useSearchParams()
  const current = monthOf(todayIso())
  const raw = params.get('month')
  const month = raw && /^\d{4}-(0[1-9]|1[0-2])$/.test(raw) && raw <= current ? raw : current
  const setMonth = (next: string) =>
    setParams(next === current ? {} : { month: next }, { replace: true })
  return { month, current, setMonth }
}

/** Sums `amount`s converted to the base currency; currencies without a rate are skipped. */
function sumInBase(expenses: Expense[], fx: FxRates) {
  let total = 0
  const missing = new Set<string>()
  for (const expense of expenses) {
    const converted = convert(expense.amount, expense.currency, fx)
    if (converted === null) missing.add(expense.currency)
    else total += converted
  }
  return { total, missing }
}

export function ExpensesPage() {
  const { month, current, setMonth } = useSelectedMonth()
  const previousMonth = addMonths(month, -1)
  const baseCurrency = useBaseCurrency()
  const fx = useFxRates(baseCurrency)
  // One request covers this month and the previous one (for the comparison).
  const expenses = useExpenses(firstDay(previousMonth), lastDay(month))
  const [dialog, setDialog] = useState<DialogState>(null)
  const guard = useRequireInvestorProfile()
  const startCreate = () => guard(() => setDialog({ mode: 'create' }))

  let content: ReactNode
  if (expenses.isPending || fx.isPending) content = <PageLoader />
  else if (expenses.isError)
    content = <ErrorState message={expenses.error.message} onRetry={() => expenses.refetch()} />
  else if (fx.isError) content = <ErrorState message={fx.error.message} onRetry={() => fx.refetch()} />
  else
    content = (
      <MonthView
        month={month}
        isCurrentMonth={month === current}
        expenses={expenses.data}
        fx={fx.data}
        onAdd={startCreate}
        onEdit={(expense) => setDialog({ mode: 'edit', expense })}
      />
    )

  return (
    <>
      <div className="mb-6 flex flex-wrap items-end justify-between gap-4">
        <div>
          <h1 className="text-2xl font-bold tracking-tight sm:text-3xl">Expenses</h1>
          <p className="mt-1 text-sm text-slate-500 dark:text-slate-400">
            Your day-to-day spending, month by month.
          </p>
        </div>
        <div className="flex flex-wrap gap-3">
          <BaseCurrencySelect />
          <Link
            to="/shopping"
            className="inline-flex h-10 items-center gap-2 rounded-xl border border-slate-200 bg-white px-4 text-sm font-medium text-slate-700 transition-colors hover:bg-slate-50 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-200 dark:hover:bg-slate-800"
          >
            <ShoppingCart className="size-4" /> Shopping lists
          </Link>
          <Button onClick={startCreate}>
            <Plus className="size-4" /> Add expense
          </Button>
        </div>
      </div>

      <div className="mb-6 flex items-center gap-2">
        <MonthButton label="Previous month" onClick={() => setMonth(previousMonth)}>
          <ChevronLeft className="size-4" />
        </MonthButton>
        <h2 className="min-w-40 text-center text-lg font-semibold" aria-live="polite">
          {formatMonth(month)}
        </h2>
        <MonthButton
          label="Next month"
          disabled={month >= current}
          onClick={() => setMonth(addMonths(month, 1))}
        >
          <ChevronRight className="size-4" />
        </MonthButton>
        {month !== current && (
          <Button variant="ghost" className="ml-1 h-9 px-3 text-sm" onClick={() => setMonth(current)}>
            This month
          </Button>
        )}
      </div>

      <div className={cn(expenses.isPlaceholderData && 'opacity-60 transition-opacity')}>{content}</div>

      <ExpenseDialog
        open={dialog !== null}
        onClose={() => setDialog(null)}
        expense={dialog?.mode === 'edit' ? dialog.expense : undefined}
        // Adding while looking at a past month defaults to that month's last day.
        defaultDate={month === current ? undefined : lastDay(month)}
      />
    </>
  )
}

function MonthButton({
  label,
  disabled,
  onClick,
  children,
}: {
  label: string
  disabled?: boolean
  onClick: () => void
  children: ReactNode
}) {
  return (
    <button
      type="button"
      aria-label={label}
      disabled={disabled}
      onClick={onClick}
      className="flex size-9 items-center justify-center rounded-lg border border-slate-200 bg-white text-slate-600 transition-colors hover:bg-slate-50 disabled:cursor-not-allowed disabled:opacity-40 dark:border-slate-800 dark:bg-slate-900 dark:text-slate-300 dark:hover:bg-slate-800"
    >
      {children}
    </button>
  )
}

function MonthView({
  month,
  isCurrentMonth,
  expenses,
  fx,
  onAdd,
  onEdit,
}: {
  month: string
  isCurrentMonth: boolean
  expenses: Expense[]
  fx: FxRates
  onAdd: () => void
  onEdit: (expense: Expense) => void
}) {
  const currency = fx.base
  const stats = useMemo(() => {
    const inMonth = expenses.filter((e) => monthOf(e.date) === month)
    const previousMonth = addMonths(month, -1)
    // Month to date vs. the same days of last month; full months for past months.
    const dayLimit = isCurrentMonth ? todayIso().slice(8) : '31'
    const previous = expenses.filter(
      (e) => monthOf(e.date) === previousMonth && e.date.slice(8) <= dayLimit,
    )

    const { total, missing } = sumInBase(inMonth, fx)
    const previousTotal = sumInBase(previous, fx).total

    const byDay = new Map<string, number>()
    const byCategory = new Map<ExpenseCategory, { value: number; count: number }>()
    for (const expense of inMonth) {
      const converted = convert(expense.amount, expense.currency, fx)
      if (converted === null) continue
      byDay.set(expense.date, (byDay.get(expense.date) ?? 0) + converted)
      const entry = byCategory.get(expense.category) ?? { value: 0, count: 0 }
      byCategory.set(expense.category, { value: entry.value + converted, count: entry.count + 1 })
    }

    const elapsedDays = isCurrentMonth ? Number(todayIso().slice(8)) : daysInMonth(month)
    const categories = [...byCategory.entries()]
      .map(([category, v]) => ({ category, ...v }))
      .sort((a, b) => b.value - a.value)

    return { inMonth, total, missing: [...missing], previousTotal, byDay, categories, elapsedDays }
  }, [expenses, month, isCurrentMonth, fx])

  if (stats.inMonth.length === 0) {
    return (
      <Card className="flex flex-col items-center border-dashed px-6 py-16 text-center">
        <div className="flex size-14 items-center justify-center rounded-2xl bg-gradient-to-br from-brand-500/15 to-sky-500/15 text-brand-600 dark:text-brand-400">
          <Receipt className="size-7" />
        </div>
        <h2 className="mt-4 text-lg font-semibold">No expenses in {formatMonth(month)}</h2>
        <p className="mt-1 max-w-sm text-sm text-slate-500 dark:text-slate-400">
          Log what you spend — supermarket, transport, going out, the gym — and see where your money
          goes each month.
        </p>
        <Button className="mt-6" onClick={onAdd}>
          <Plus className="size-4" /> Add expense
        </Button>
      </Card>
    )
  }

  const bars = Array.from({ length: daysInMonth(month) }, (_, i) => {
    const date = `${month}-${String(i + 1).padStart(2, '0')}`
    return { key: date, axisLabel: String(i + 1), label: formatDate(date), value: stats.byDay.get(date) ?? 0 }
  })
  const top = stats.categories[0]
  const previousMonthName = parseIsoDate(firstDay(addMonths(month, -1))).toLocaleDateString(
    undefined,
    { month: 'long' },
  )

  return (
    <div className="space-y-6">
      <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
        <Card className="relative overflow-hidden p-5 sm:col-span-2 lg:col-span-1">
          <div className="pointer-events-none absolute -right-10 -top-10 size-32 rounded-full bg-gradient-to-br from-brand-500/20 to-sky-500/20 blur-2xl" />
          <TileLabel icon={<Receipt className="size-4" />}>
            {isCurrentMonth ? 'Spent so far' : 'Spent'}
          </TileLabel>
          <p className="relative mt-2 text-3xl font-semibold tracking-tight tabular-nums">
            {formatMoney(stats.total, currency)}
          </p>
          <p className="relative mt-2 flex flex-wrap items-center gap-2 text-sm text-slate-500 dark:text-slate-400">
            {stats.previousTotal > 0 ? (
              <>
                <ChangeBadge
                  current={stats.total}
                  previous={stats.previousTotal}
                  currency={currency}
                  positiveIsGood={false}
                />
                {isCurrentMonth ? `vs same days of ${previousMonthName}` : `vs ${previousMonthName}`}
              </>
            ) : (
              `${stats.inMonth.length} ${stats.inMonth.length === 1 ? 'expense' : 'expenses'}`
            )}
          </p>
          {stats.missing.length > 0 && (
            <p className="relative mt-1 text-xs text-amber-700 dark:text-amber-300">
              Excludes {stats.missing.join(', ')} (no exchange rate)
            </p>
          )}
        </Card>
        <Card className="p-5">
          <TileLabel icon={<CalendarRange className="size-4" />}>Daily average</TileLabel>
          <p className="mt-2 text-3xl font-semibold tracking-tight tabular-nums">
            {formatMoney(stats.total / stats.elapsedDays, currency)}
          </p>
          <p className="mt-1 text-sm text-slate-500 dark:text-slate-400">
            over {stats.elapsedDays} {stats.elapsedDays === 1 ? 'day' : 'days'}
          </p>
        </Card>
        <Card className="p-5">
          <TileLabel icon={<TrendingUp className="size-4" />}>Top category</TileLabel>
          <p className="mt-2 truncate text-3xl font-semibold tracking-tight">
            {top ? EXPENSE_CATEGORY_META[top.category].label : '—'}
          </p>
          <p className="mt-1 text-sm text-slate-500 dark:text-slate-400">
            {top &&
              `${formatMoney(top.value, currency)} · ${Math.round((top.value / stats.total) * 100)}% of spending`}
          </p>
        </Card>
      </div>

      <Card className="p-5 sm:p-6">
        <h2 className="font-semibold">Spending per day</h2>
        <div className="mt-4">
          <BarChart bars={bars} currency={currency} label="Spending per day" />
        </div>
      </Card>

      <div className="grid items-start gap-6 lg:grid-cols-5">
        <CategoryBreakdown
          className="lg:col-span-2"
          rows={stats.categories}
          total={stats.total}
          currency={currency}
        />
        <ExpenseList className="lg:col-span-3" expenses={stats.inMonth} fx={fx} onEdit={onEdit} />
      </div>

      {stats.inMonth.some((e) => e.currency !== currency) ? (
        <p className="text-xs text-slate-500 dark:text-slate-400">
          Totals in {currency}, converted with {fx.source} from {formatDate(fx.asOf)}.
        </p>
      ) : null}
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

function CategoryIcon({ category }: { category: ExpenseCategory }) {
  const Icon = EXPENSE_CATEGORY_META[category].icon
  return (
    <div className="flex size-10 shrink-0 items-center justify-center rounded-xl bg-slate-100 text-slate-600 dark:bg-slate-800 dark:text-slate-300">
      <Icon className="size-5" aria-hidden />
    </div>
  )
}

function CategoryBreakdown({
  rows,
  total,
  currency,
  className,
}: {
  rows: { category: ExpenseCategory; value: number; count: number }[]
  total: number
  currency: string
  className?: string
}) {
  return (
    <Card className={cn('p-5 sm:p-6', className)}>
      <h2 className="flex items-center gap-2 font-semibold">
        <Tags className="size-4 text-slate-400" aria-hidden /> By category
      </h2>
      <ul className="mt-4 space-y-4">
        {rows.map((row) => {
          const share = total > 0 ? row.value / total : 0
          return (
            <li key={row.category} className="flex items-center gap-3">
              <CategoryIcon category={row.category} />
              <div className="min-w-0 flex-1">
                <div className="flex items-baseline justify-between gap-3 text-sm">
                  <span className="truncate font-medium">
                    {EXPENSE_CATEGORY_META[row.category].label}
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
    </Card>
  )
}

/** Expenses grouped by day (newest first) with a subtotal per day. */
function ExpenseList({
  expenses,
  fx,
  onEdit,
  className,
}: {
  expenses: Expense[]
  fx: FxRates
  onEdit: (expense: Expense) => void
  className?: string
}) {
  const days = useMemo(() => {
    const groups = new Map<string, Expense[]>()
    for (const expense of expenses) groups.set(expense.date, [...(groups.get(expense.date) ?? []), expense])
    return [...groups.entries()].sort(([a], [b]) => b.localeCompare(a))
  }, [expenses])

  return (
    <Card className={cn('overflow-hidden', className)}>
      <h2 className="px-5 pt-5 font-semibold sm:px-6">Transactions</h2>
      <div className="mt-3">
        {days.map(([date, items]) => (
          <section key={date} aria-label={formatDate(date)}>
            <div className="flex items-center justify-between border-y border-slate-100 bg-slate-50 px-5 py-1.5 text-xs font-medium text-slate-500 sm:px-6 dark:border-slate-800 dark:bg-slate-800/40 dark:text-slate-400">
              <span>
                {parseIsoDate(date).toLocaleDateString(undefined, {
                  weekday: 'short',
                  month: 'short',
                  day: 'numeric',
                })}
              </span>
              <span className="tabular-nums">{formatMoney(sumInBase(items, fx).total, fx.base)}</span>
            </div>
            <ul className="divide-y divide-slate-100 dark:divide-slate-800">
              {items.map((expense) => {
                const meta = EXPENSE_CATEGORY_META[expense.category]
                const converted =
                  expense.currency !== fx.base ? convert(expense.amount, expense.currency, fx) : null
                return (
                  <li key={expense.id}>
                    <button
                      type="button"
                      onClick={() => onEdit(expense)}
                      className="flex w-full items-center gap-3 px-5 py-3 text-left transition-colors hover:bg-slate-50 focus-visible:bg-slate-50 focus-visible:outline-none sm:px-6 dark:hover:bg-slate-800/50 dark:focus-visible:bg-slate-800/50"
                    >
                      <CategoryIcon category={expense.category} />
                      <div className="min-w-0 flex-1">
                        <p className="truncate font-medium">{expense.description ?? meta.label}</p>
                        <div className="flex flex-wrap items-center gap-2 text-sm text-slate-500 dark:text-slate-400">
                          {expense.description && <span className="truncate">{meta.label}</span>}
                          {expense.shoppingListId && (
                            <Link
                              to={`/shopping/${expense.shoppingListId}`}
                              onClick={(e) => e.stopPropagation()}
                              className="inline-flex items-center gap-1 rounded-full bg-brand-50 px-2 py-0.5 text-xs font-medium text-brand-700 hover:bg-brand-100 dark:bg-emerald-950/50 dark:text-emerald-300"
                            >
                              <ShoppingCart className="size-3" /> Shopping list
                            </Link>
                          )}
                        </div>
                      </div>
                      <div className="text-right">
                        <p className="font-semibold tabular-nums">
                          {formatMoney(expense.amount, expense.currency)}
                        </p>
                        {converted !== null && (
                          <p className="text-xs text-slate-500 tabular-nums dark:text-slate-400">
                            ≈ {formatMoney(converted, fx.base)}
                          </p>
                        )}
                      </div>
                    </button>
                  </li>
                )
              })}
            </ul>
          </section>
        ))}
      </div>
    </Card>
  )
}
