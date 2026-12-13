import type { Expense, ExpenseCategory } from '@/features/expenses/types'
import { ApiError } from '@/lib/http'
import { mockDelay, newId } from '@/lib/mock'
import type { NudgesApi } from './api'
import {
  DEFAULT_IMPULSIVE_CATEGORIES,
  type NudgeDashboard,
  type NudgeGoal,
  type NudgeLog,
  type NudgePrediction,
  type NudgeStats,
  type RiskCluster,
} from './types'

const GOAL_KEY = 'pf.mock.nudgeGoal'
const LOGS_KEY = 'pf.mock.nudges'
const EXPENSES_KEY = 'pf.mock.expenses'
const PREFS_KEY = 'pf.mock.preferences'

const DAY_NAMES = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'] as const

function loadGoal(): NudgeGoal | null {
  try {
    const raw = localStorage.getItem(GOAL_KEY)
    if (raw) return JSON.parse(raw) as NudgeGoal
  } catch {
    // ignore
  }
  return null
}

function saveGoal(goal: NudgeGoal) {
  localStorage.setItem(GOAL_KEY, JSON.stringify(goal))
}

function loadLogs(): NudgeLog[] {
  try {
    const raw = localStorage.getItem(LOGS_KEY)
    if (raw) return JSON.parse(raw) as NudgeLog[]
  } catch {
    // ignore
  }
  return []
}

function saveLogs(logs: NudgeLog[]) {
  localStorage.setItem(LOGS_KEY, JSON.stringify(logs))
}

function loadExpenses(): Expense[] {
  try {
    const raw = localStorage.getItem(EXPENSES_KEY)
    if (raw) return JSON.parse(raw) as Expense[]
  } catch {
    // ignore
  }
  return []
}

function loadBaseCurrency(): string {
  try {
    const raw = localStorage.getItem(PREFS_KEY)
    if (raw) {
      const parsed = JSON.parse(raw) as { baseCurrency?: string }
      if (parsed.baseCurrency) return parsed.baseCurrency
    }
  } catch {
    // ignore
  }
  return 'USD'
}

function progressPct(cur: number, tgt: number): number {
  if (tgt <= 0) return 0
  return Math.max(0, Math.min(100, Math.round((cur / tgt) * 100)))
}

function computeStats(goal: NudgeGoal | null, logs: NudgeLog[]): NudgeStats {
  const pendingCount = logs.filter((n) => n.outcome === 'pending').length
  const avoidedCount = logs.filter((n) => n.outcome === 'avoided').length
  const spentCount = logs.filter((n) => n.outcome === 'spent').length
  const dismissedCount = logs.filter((n) => n.outcome === 'dismissed').length
  const decided = avoidedCount + spentCount
  const avoidanceRatePct = decided === 0 ? 0 : Math.round((avoidedCount / decided) * 100)
  const rescuedCashTotal =
    goal?.rescuedCashTotal ??
    logs
      .filter((n) => n.outcome === 'avoided')
      .reduce((sum, n) => sum + (n.actualSaved ?? n.estimatedSaved), 0)

  return {
    totalNudges: logs.length,
    pendingCount,
    avoidedCount,
    spentCount,
    dismissedCount,
    avoidanceRatePct,
    rescuedCashTotal: Number(rescuedCashTotal.toFixed(2)),
    currency: goal?.currency ?? loadBaseCurrency(),
  }
}

export const mockNudgesApi: NudgesApi = {
  async dashboard(): Promise<NudgeDashboard> {
    await mockDelay()
    const goal = loadGoal()
    const logs = loadLogs().sort((a, b) => b.createdAt.localeCompare(a.createdAt))
    return {
      goal,
      stats: computeStats(goal, logs),
      recentNudges: logs.slice(0, 20),
    }
  },

  async saveGoal(input): Promise<NudgeGoal> {
    await mockDelay(300)
    const existing = loadGoal()
    const now = new Date().toISOString()
    const currentAmount = input.currentAmount ?? existing?.currentAmount ?? 0
    const goal: NudgeGoal = {
      goalName: input.goalName.trim(),
      targetAmount: input.targetAmount,
      currentAmount,
      rescuedCashTotal: existing?.rescuedCashTotal ?? 0,
      currency: input.currency,
      targetCategories:
        input.targetCategories && input.targetCategories.length > 0
          ? input.targetCategories
          : (existing?.targetCategories ?? DEFAULT_IMPULSIVE_CATEGORIES),
      notificationsEnabled: input.notificationsEnabled ?? existing?.notificationsEnabled ?? true,
      progressPct: progressPct(currentAmount, input.targetAmount),
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    }
    saveGoal(goal)
    return goal
  },

  async analyze(_tzOffsetMinutes, lookbackDays = 90): Promise<NudgePrediction> {
    await mockDelay(450)
    const cutoff = new Date()
    cutoff.setDate(cutoff.getDate() - lookbackDays)
    const cutoffIso = cutoff.toISOString().slice(0, 10)
    const expenses = loadExpenses().filter((e) => e.date >= cutoffIso)

    if (expenses.length < 5) {
      throw new ApiError(
        `Record at least 5 expenses in the last ${lookbackDays} days to detect spending windows (currently ${expenses.length}).`,
        422,
        'INSUFFICIENT_EXPENSE_DATA',
      )
    }

    const goal = loadGoal()
    const currency = goal?.currency ?? loadBaseCurrency()
    const targetSet = new Set<ExpenseCategory>(goal?.targetCategories ?? DEFAULT_IMPULSIVE_CATEGORIES)
    const groups = new Map<string, { day: string; dayIdx: number; category: ExpenseCategory; hour: number; count: number; total: number }>()

    for (const e of expenses) {
      if (!targetSet.has(e.category)) continue
      const [y, m, d] = e.date.split('-').map(Number)
      const localDate = new Date(y, m - 1, d)
      let hour = new Date(e.createdAt).getHours()
      let dayIdx = localDate.getDay()
      if (e.spentTime && /^\d{2}:\d{2}$/.test(e.spentTime)) {
        hour = Number(e.spentTime.slice(0, 2))
      } else {
        dayIdx = new Date(e.createdAt).getDay()
      }
      const day = DAY_NAMES[dayIdx]
      const key = `${day}|${e.category}|${hour}`
      const prev = groups.get(key)
      if (prev) {
        prev.count += 1
        prev.total += e.amount
      } else {
        groups.set(key, { day, dayIdx, category: e.category, hour, count: 1, total: e.amount })
      }
    }

    if (groups.size === 0) {
      throw new ApiError(
        'No spending found in your monitored categories yet. Log a few expenses or adjust your monitored categories.',
        422,
        'NO_IMPULSIVE_PATTERN',
      )
    }

    const entries = [...groups.values()]
    const maxCount = Math.max(...entries.map((x) => x.count), 1)
    const maxSpent = Math.max(...entries.map((x) => x.total), 1)

    const ranked: (RiskCluster & { dayIdx: number })[] = entries
      .map((x) => {
        const score = Number(((x.count / maxCount) * 0.6 + (x.total / maxSpent) * 0.4).toFixed(2))
        return {
          day: x.day,
          dayIdx: x.dayIdx,
          category: x.category,
          hour: x.hour,
          transactionCount: x.count,
          totalSpent: Number(x.total.toFixed(2)),
          averageSpent: Number((x.total / x.count).toFixed(2)),
          vulnerabilityScore: score,
        }
      })
      .sort((a, b) => b.vulnerabilityScore - a.vulnerabilityScore || b.transactionCount - a.transactionCount || b.totalSpent - a.totalSpent)

    const best = ranked[0]
    const triggerDay = best.hour === 0 ? DAY_NAMES[(best.dayIdx + 6) % 7] : best.day
    const triggerHour = best.hour === 0 ? 23 : best.hour - 1
    const triggerMinute = 30
    const goalTail = goal?.goalName ? ` toward ${goal.goalName}!` : '!'
    const suggestedMessage = `Heads up! ${best.day}s around ${String(best.hour).padStart(2, '0')}:00 usually mean ${best.category} spending. Skip it today and rescue ~${currency} ${best.averageSpent.toFixed(2)}${goalTail}`

    const now = new Date().toISOString()
    const logged: NudgeLog = {
      id: newId('ndg'),
      criticalDay: best.day,
      criticalCategory: best.category,
      criticalHour: best.hour,
      triggerTime: { day: triggerDay, hour: triggerHour, minute: triggerMinute },
      vulnerabilityScore: best.vulnerabilityScore,
      nudgeMessage: suggestedMessage,
      estimatedSaved: best.averageSpent,
      currency,
      outcome: 'pending',
      actualSaved: null,
      createdAt: now,
      resolvedAt: null,
    }
    saveLogs([logged, ...loadLogs()])

    return {
      loggedNudgeId: logged.id,
      calculatedAt: now,
      currency,
      analyzedExpensesCount: expenses.length,
      criticalDay: best.day,
      criticalCategory: best.category,
      averageCriticalHour: best.hour,
      vulnerabilityScore: best.vulnerabilityScore,
      estimatedSavings: best.averageSpent,
      triggerTime: logged.triggerTime,
      suggestedMessage,
      topClusters: ranked.slice(0, 5).map((r) => ({
        day: r.day,
        category: r.category,
        hour: r.hour,
        transactionCount: r.transactionCount,
        totalSpent: r.totalSpent,
        averageSpent: r.averageSpent,
        vulnerabilityScore: r.vulnerabilityScore,
      })),
      missingRates: [],
    }
  },

  async resolve(id, input): Promise<NudgeLog> {
    await mockDelay(250)
    const logs = loadLogs()
    const idx = logs.findIndex((n) => n.id === id)
    if (idx === -1) throw new ApiError('No nudge with this id.', 404, 'NUDGE_NOT_FOUND')
    if (logs[idx].outcome !== 'pending') {
      throw new ApiError('This nudge has already been resolved.', 409, 'NUDGE_ALREADY_RESOLVED')
    }
    const now = new Date().toISOString()
    const savedAmt = input.outcome === 'avoided' ? (input.actualSaved ?? logs[idx].estimatedSaved) : null
    const updated: NudgeLog = {
      ...logs[idx],
      outcome: input.outcome,
      actualSaved: savedAmt,
      resolvedAt: now,
    }
    logs[idx] = updated
    saveLogs(logs)

    if (input.outcome === 'avoided' && savedAmt && savedAmt > 0) {
      const goal = loadGoal()
      if (goal) {
        const nextCurrent = Number((goal.currentAmount + savedAmt).toFixed(2))
        const nextRescued = Number((goal.rescuedCashTotal + savedAmt).toFixed(2))
        saveGoal({
          ...goal,
          currentAmount: nextCurrent,
          rescuedCashTotal: nextRescued,
          progressPct: progressPct(nextCurrent, goal.targetAmount),
          updatedAt: now,
        })
      }
    }
    return updated
  },
}
