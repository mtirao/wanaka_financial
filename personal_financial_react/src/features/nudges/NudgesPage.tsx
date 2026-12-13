import {
  BellRing,
  CalendarClock,
  CheckCircle2,
  Flame,
  PiggyBank,
  RefreshCw,
  ShieldCheck,
  Sparkles,
  Target,
  XCircle,
} from 'lucide-react'
import { useState } from 'react'
import { Link } from 'react-router-dom'
import { Alert } from '@/components/ui/Alert'
import { Button } from '@/components/ui/Button'
import { Card } from '@/components/ui/Card'
import { EmptyState, ErrorState, PageLoader } from '@/components/ui/PageStates'
import { EXPENSE_CATEGORY_META } from '@/features/expenses/categories'
import { cn } from '@/lib/cn'
import { formatMoney } from '@/lib/format'
import { GoalDialog } from './components/GoalDialog'
import { useAnalyzeNudges, useNudgeDashboard, useResolveNudge } from './hooks'
import type { NudgeLog, NudgePrediction } from './types'

function pad2(n: number): string {
  return String(n).padStart(2, '0')
}

function formatTrigger(day: string, hour: number, minute: number): string {
  return `${day} at ${pad2(hour)}:${pad2(minute)}`
}

function formatTimestamp(iso: string): string {
  const date = new Date(iso)
  if (Number.isNaN(date.getTime())) return iso
  return new Intl.DateTimeFormat(undefined, {
    month: 'short',
    day: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
  }).format(date)
}

export function NudgesPage() {
  const { data, isLoading, isError, error, refetch } = useNudgeDashboard()
  const analyze = useAnalyzeNudges()
  const [goalOpen, setGoalOpen] = useState(false)
  const [freshPrediction, setFreshPrediction] = useState<NudgePrediction | null>(null)

  if (isLoading) return <PageLoader />
  if (isError || !data) {
    return (
      <ErrorState
        message={error?.message ?? 'Could not load behavioral nudges.'}
        onRetry={() => refetch()}
      />
    )
  }

  const { goal, stats, recentNudges } = data
  const latestLog = recentNudges[0] ?? null

  const activeWindow = freshPrediction
    ? {
        criticalDay: freshPrediction.criticalDay,
        criticalCategory: freshPrediction.criticalCategory,
        criticalHour: freshPrediction.averageCriticalHour,
        vulnerabilityScore: freshPrediction.vulnerabilityScore,
        triggerTime: freshPrediction.triggerTime,
        message: freshPrediction.suggestedMessage,
        estimatedSaved: freshPrediction.estimatedSavings,
        currency: freshPrediction.currency,
        topClusters: freshPrediction.topClusters,
        missingRates: freshPrediction.missingRates,
        analyzedCount: freshPrediction.analyzedExpensesCount,
      }
    : latestLog
      ? {
          criticalDay: latestLog.criticalDay,
          criticalCategory: latestLog.criticalCategory,
          criticalHour: latestLog.criticalHour,
          vulnerabilityScore: latestLog.vulnerabilityScore,
          triggerTime: latestLog.triggerTime,
          message: latestLog.nudgeMessage,
          estimatedSaved: latestLog.estimatedSaved,
          currency: latestLog.currency,
          topClusters: [],
          missingRates: [],
          analyzedCount: null,
        }
      : null

  const handleAnalyze = () => {
    analyze.mutate(90, {
      onSuccess: (prediction) => setFreshPrediction(prediction),
    })
  }

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-start justify-between gap-4">
        <div>
          <h1 className="text-2xl font-bold tracking-tight">Behavioral Nudges</h1>
          <p className="mt-1 text-sm text-slate-500 dark:text-slate-400">
            Predict impulse spending windows from your expense history and route saved cash toward your goal.
          </p>
        </div>
        <div className="flex flex-wrap items-center gap-2.5">
          <Button variant="secondary" onClick={() => setGoalOpen(true)}>
            <Target className="size-4" />
            {goal ? 'Edit goal & settings' : 'Set savings goal'}
          </Button>
          <Button onClick={handleAnalyze} loading={analyze.isPending}>
            {activeWindow ? <RefreshCw className="size-4" /> : <Sparkles className="size-4" />}
            {activeWindow ? 'Refresh analysis' : 'Run analysis'}
          </Button>
        </div>
      </div>

      {analyze.isError && (
        <Alert>
          <span>{analyze.error.message} </span>
          <Link to="/expenses" className="font-semibold underline">
            Go to Expenses
          </Link>
        </Alert>
      )}

      {/* Top KPI Grid: Rescued Cash + North Star Goal */}
      <div className="grid gap-4 md:grid-cols-2">
        <Card className="p-6">
          <div className="flex items-center justify-between">
            <span className="text-xs font-semibold uppercase tracking-wider text-slate-500 dark:text-slate-400">
              Rescued cash
            </span>
            <span className="flex size-9 items-center justify-center rounded-xl bg-emerald-50 text-emerald-600 dark:bg-emerald-950/50 dark:text-emerald-400">
              <PiggyBank className="size-5" aria-hidden />
            </span>
          </div>
          <p className="mt-3 text-3xl font-bold tracking-tight">
            {formatMoney(stats.rescuedCashTotal, stats.currency)}
          </p>
          <p className="mt-1 text-sm text-slate-500 dark:text-slate-400">
            {stats.avoidedCount > 0
              ? `${stats.avoidedCount} impulse ${stats.avoidedCount === 1 ? 'run' : 'runs'} avoided · ${stats.avoidanceRatePct}% success rate`
              : 'Mark a nudge as skipped to rescue cash toward your goal.'}
          </p>
        </Card>

        <Card className="p-6">
          <div className="flex items-center justify-between">
            <span className="text-xs font-semibold uppercase tracking-wider text-slate-500 dark:text-slate-400">
              North Star goal
            </span>
            <span className="flex size-9 items-center justify-center rounded-xl bg-sky-50 text-sky-600 dark:bg-sky-950/50 dark:text-sky-400">
              <Target className="size-5" aria-hidden />
            </span>
          </div>
          {goal ? (
            <>
              <div className="mt-3 flex items-baseline justify-between gap-2">
                <p className="truncate text-xl font-bold tracking-tight">{goal.goalName}</p>
                <span className="text-sm font-semibold text-brand-600 dark:text-brand-400">
                  {goal.progressPct}%
                </span>
              </div>
              <div className="mt-3 h-2.5 w-full overflow-hidden rounded-full bg-slate-100 dark:bg-slate-800">
                <div
                  className="h-full rounded-full bg-gradient-to-r from-brand-500 to-sky-500 transition-all"
                  style={{ width: `${goal.progressPct}%` }}
                />
              </div>
              <p className="mt-2 text-sm text-slate-500 dark:text-slate-400">
                {formatMoney(goal.currentAmount, goal.currency)} of{' '}
                {formatMoney(goal.targetAmount, goal.currency)}
              </p>
            </>
          ) : (
            <div className="mt-3 flex items-center justify-between gap-3">
              <p className="text-sm text-slate-500 dark:text-slate-400">
                Give your nudges a personal target (like a trip or emergency fund).
              </p>
              <Button variant="secondary" onClick={() => setGoalOpen(true)}>
                Set goal
              </Button>
            </div>
          )}
        </Card>
      </div>

      {/* Predictive Vulnerability Diagnosis */}
      {activeWindow ? (
        <div className="grid gap-4 lg:grid-cols-2">
          <Card className="p-6">
            <div className="flex items-center justify-between">
              <h2 className="text-xs font-semibold uppercase tracking-wider text-slate-500 dark:text-slate-400">
                Peak vulnerability window
              </h2>
              <span className="inline-flex items-center gap-1 rounded-full bg-amber-50 px-2.5 py-0.5 text-xs font-semibold text-amber-700 dark:bg-amber-950/50 dark:text-amber-300">
                <Flame className="size-3.5" aria-hidden />
                Score {Math.round(activeWindow.vulnerabilityScore * 100)}/100
              </span>
            </div>

            <dl className="mt-4 grid grid-cols-2 gap-4 sm:grid-cols-3">
              <div>
                <dt className="text-xs text-slate-500 dark:text-slate-400">Target day</dt>
                <dd className="mt-1 text-base font-semibold">{activeWindow.criticalDay}</dd>
              </div>
              <div>
                <dt className="text-xs text-slate-500 dark:text-slate-400">Category</dt>
                <dd className="mt-1 text-base font-semibold">
                  {EXPENSE_CATEGORY_META[activeWindow.criticalCategory]?.label ?? activeWindow.criticalCategory}
                </dd>
              </div>
              <div>
                <dt className="text-xs text-slate-500 dark:text-slate-400">Peak hour</dt>
                <dd className="mt-1 text-base font-semibold">{pad2(activeWindow.criticalHour)}:00</dd>
              </div>
            </dl>

            <div className="mt-5">
              <div className="flex justify-between text-xs text-slate-500 dark:text-slate-400">
                <span>Vulnerability weight (60% frequency · 40% spend)</span>
                <span className="font-medium text-slate-700 dark:text-slate-200">
                  Est. {formatMoney(activeWindow.estimatedSaved, activeWindow.currency)}/run
                </span>
              </div>
              <div className="mt-1.5 h-2 w-full overflow-hidden rounded-full bg-slate-100 dark:bg-slate-800">
                <div
                  className="h-full rounded-full bg-gradient-to-r from-amber-500 to-rose-500"
                  style={{ width: `${Math.min(100, Math.round(activeWindow.vulnerabilityScore * 100))}%` }}
                />
              </div>
            </div>

            {activeWindow.missingRates.length > 0 && (
              <p className="mt-3 text-xs text-amber-600 dark:text-amber-400">
                Excluded currencies without FX rates: {activeWindow.missingRates.join(', ')}.
              </p>
            )}
          </Card>

          <Card className="border-l-4 border-l-brand-500 bg-gradient-to-br from-white to-brand-50/40 p-6 dark:from-slate-900 dark:to-emerald-950/20">
            <div className="flex items-center justify-between">
              <h2 className="text-xs font-semibold uppercase tracking-wider text-brand-700 dark:text-brand-400">
                Preventive nudge alert
              </h2>
              <BellRing className="size-4 text-brand-600 dark:text-brand-400" aria-hidden />
            </div>
            <p className="mt-3 flex items-center gap-2 text-sm font-semibold text-slate-900 dark:text-white">
              <CalendarClock className="size-4 text-brand-600 dark:text-brand-400" aria-hidden />
              Trigger: {formatTrigger(activeWindow.triggerTime.day, activeWindow.triggerTime.hour, activeWindow.triggerTime.minute)}{' '}
              <span className="font-normal text-slate-500 dark:text-slate-400">(30 min prior)</span>
            </p>
            <blockquote className="mt-3 rounded-xl bg-white/80 p-3.5 text-sm italic text-slate-700 ring-1 ring-slate-200/70 dark:bg-slate-900/70 dark:text-slate-200 dark:ring-slate-800">
              “{activeWindow.message}”
            </blockquote>
            <p className="mt-3 flex items-center gap-1.5 text-xs font-medium text-emerald-700 dark:text-emerald-400">
              <ShieldCheck className="size-4" aria-hidden />
              Open the iOS or macOS app and refresh Nudges to arm this weekly local notification.
            </p>
          </Card>
        </div>
      ) : (
        <EmptyState
          icon={<Sparkles className="size-7" />}
          title="No spending pattern analyzed yet"
          description="Once you have at least 5 expenses logged in the last 90 days, run the analysis to uncover your highest-risk impulse window."
          action={
            <Button onClick={handleAnalyze} loading={analyze.isPending}>
              <Sparkles className="size-4" /> Run behavioral analysis
            </Button>
          }
        />
      )}

      {/* Secondary clusters table when freshly analyzed */}
      {activeWindow && activeWindow.topClusters.length > 1 && (
        <Card className="p-6">
          <h2 className="text-sm font-semibold">Top spending hotspots</h2>
          <p className="mt-0.5 text-xs text-slate-500 dark:text-slate-400">
            Ranked across {activeWindow.analyzedCount} expenses in the last 90 days.
          </p>
          <div className="mt-4 overflow-x-auto">
            <table className="w-full text-left text-sm">
              <thead>
                <tr className="border-b border-slate-200 text-xs text-slate-500 dark:border-slate-800 dark:text-slate-400">
                  <th className="pb-2 font-medium">Window</th>
                  <th className="pb-2 font-medium">Category</th>
                  <th className="pb-2 text-right font-medium">Visits</th>
                  <th className="pb-2 text-right font-medium">Avg / visit</th>
                  <th className="pb-2 text-right font-medium">Total</th>
                  <th className="pb-2 text-right font-medium">Score</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100 dark:divide-slate-800/70">
                {activeWindow.topClusters.map((c) => (
                  <tr key={`${c.day}-${c.category}-${c.hour}`}>
                    <td className="py-2.5 font-medium">
                      {c.day} · {pad2(c.hour)}:00
                    </td>
                    <td className="py-2.5 text-slate-600 dark:text-slate-300">
                      {EXPENSE_CATEGORY_META[c.category]?.label ?? c.category}
                    </td>
                    <td className="py-2.5 text-right tabular-nums">{c.transactionCount}</td>
                    <td className="py-2.5 text-right tabular-nums">
                      {formatMoney(c.averageSpent, activeWindow.currency)}
                    </td>
                    <td className="py-2.5 text-right tabular-nums">
                      {formatMoney(c.totalSpent, activeWindow.currency)}
                    </td>
                    <td className="py-2.5 text-right font-semibold tabular-nums">
                      {Math.round(c.vulnerabilityScore * 100)}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </Card>
      )}

      {/* Nudge history & check-in feedback loop */}
      {recentNudges.length > 0 && (
        <Card className="p-6">
          <div className="flex items-center justify-between">
            <div>
              <h2 className="text-sm font-semibold">Nudge check-ins & history</h2>
              <p className="mt-0.5 text-xs text-slate-500 dark:text-slate-400">
                Confirm whether you skipped an impulse run to credit rescued cash toward your goal.
              </p>
            </div>
          </div>
          <ul className="mt-4 divide-y divide-slate-100 dark:divide-slate-800">
            {recentNudges.map((nudge) => (
              <NudgeHistoryRow key={nudge.id} nudge={nudge} />
            ))}
          </ul>
        </Card>
      )}

      <GoalDialog open={goalOpen} onClose={() => setGoalOpen(false)} goal={goal} />
    </div>
  )
}

function NudgeHistoryRow({ nudge }: { nudge: NudgeLog }) {
  const resolve = useResolveNudge()
  const [confirmingSkip, setConfirmingSkip] = useState(false)
  const [savedInput, setSavedInput] = useState(String(nudge.estimatedSaved))

  const submitAvoided = () => {
    const parsed = Number(savedInput)
    const actualSaved = Number.isFinite(parsed) && parsed >= 0 ? parsed : nudge.estimatedSaved
    resolve.mutate(
      { id: nudge.id, input: { outcome: 'avoided', actualSaved } },
      { onSuccess: () => setConfirmingSkip(false) },
    )
  }

  return (
    <li className="py-4 first:pt-0 last:pb-0">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="min-w-0 flex-1">
          <div className="flex flex-wrap items-center gap-2 text-xs text-slate-500 dark:text-slate-400">
            <span className="font-semibold text-slate-800 dark:text-slate-200">
              {nudge.criticalDay} {pad2(nudge.criticalHour)}:00 ·{' '}
              {EXPENSE_CATEGORY_META[nudge.criticalCategory]?.label ?? nudge.criticalCategory}
            </span>
            <span>·</span>
            <span>{formatTimestamp(nudge.createdAt)}</span>
          </div>
          <p className="mt-1 text-sm text-slate-700 dark:text-slate-300">{nudge.nudgeMessage}</p>
        </div>

        <div className="flex items-center gap-2">
          {nudge.outcome === 'pending' ? (
            confirmingSkip ? (
              <div className="flex flex-wrap items-center gap-2">
                <input
                  type="number"
                  step="0.01"
                  min="0"
                  aria-label="Amount rescued"
                  value={savedInput}
                  onChange={(e) => setSavedInput(e.target.value)}
                  className="w-24 rounded-lg border border-slate-300 bg-white px-2.5 py-1.5 text-sm dark:border-slate-700 dark:bg-slate-900"
                />
                <Button onClick={submitAvoided} loading={resolve.isPending} className="px-3 py-1.5 text-xs">
                  Confirm rescue
                </Button>
                <Button
                  variant="ghost"
                  onClick={() => setConfirmingSkip(false)}
                  className="px-2 py-1.5 text-xs"
                >
                  Cancel
                </Button>
              </div>
            ) : (
              <>
                <Button
                  onClick={() => setConfirmingSkip(true)}
                  className="px-3 py-1.5 text-xs"
                >
                  <CheckCircle2 className="size-3.5" /> I skipped it!
                </Button>
                <Button
                  variant="secondary"
                  loading={resolve.isPending}
                  onClick={() => resolve.mutate({ id: nudge.id, input: { outcome: 'spent' } })}
                  className="px-3 py-1.5 text-xs"
                >
                  Spent anyway
                </Button>
                <Button
                  variant="ghost"
                  loading={resolve.isPending}
                  onClick={() => resolve.mutate({ id: nudge.id, input: { outcome: 'dismissed' } })}
                  aria-label="Dismiss nudge"
                  className="px-2 py-1.5 text-xs text-slate-500"
                >
                  <XCircle className="size-4" />
                </Button>
              </>
            )
          ) : (
            <OutcomeBadge nudge={nudge} />
          )}
        </div>
      </div>
      {resolve.isError && <p className="mt-2 text-xs text-rose-500">{resolve.error.message}</p>}
    </li>
  )
}

function OutcomeBadge({ nudge }: { nudge: NudgeLog }) {
  if (nudge.outcome === 'avoided') {
    const saved = nudge.actualSaved ?? nudge.estimatedSaved
    return (
      <span className="inline-flex items-center gap-1 rounded-full bg-emerald-50 px-2.5 py-1 text-xs font-semibold text-emerald-700 dark:bg-emerald-950/50 dark:text-emerald-300">
        <CheckCircle2 className="size-3.5" aria-hidden />
        Rescued +{formatMoney(saved, nudge.currency)}
      </span>
    )
  }
  if (nudge.outcome === 'spent') {
    return (
      <span
        className={cn(
          'inline-flex items-center rounded-full bg-rose-50 px-2.5 py-1 text-xs font-medium text-rose-700 dark:bg-rose-950/50 dark:text-rose-300',
        )}
      >
        Spent anyway
      </span>
    )
  }
  return (
    <span className="inline-flex items-center rounded-full bg-slate-100 px-2.5 py-1 text-xs font-medium text-slate-600 dark:bg-slate-800 dark:text-slate-400">
      Dismissed
    </span>
  )
}
