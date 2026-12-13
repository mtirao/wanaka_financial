import type { ExpenseCategory } from '@/features/expenses/types'

export const DEFAULT_IMPULSIVE_CATEGORIES: ExpenseCategory[] = ['dining', 'shopping', 'entertainment']

export type NudgeOutcome = 'pending' | 'avoided' | 'spent' | 'dismissed'
export type ResolveNudgeOutcome = 'avoided' | 'spent' | 'dismissed'

export interface NudgeTriggerTime {
  day: string
  hour: number
  minute: number
}

export interface RiskCluster {
  day: string
  category: ExpenseCategory
  hour: number
  transactionCount: number
  totalSpent: number
  averageSpent: number
  vulnerabilityScore: number
}

export interface NudgeGoal {
  goalName: string
  targetAmount: number
  currentAmount: number
  rescuedCashTotal: number
  currency: string
  targetCategories: ExpenseCategory[]
  notificationsEnabled: boolean
  progressPct: number
  createdAt: string
  updatedAt: string
}

export interface UpsertNudgeGoalInput {
  goalName: string
  targetAmount: number
  currentAmount?: number
  currency: string
  targetCategories?: ExpenseCategory[]
  notificationsEnabled?: boolean
}

export interface NudgePrediction {
  loggedNudgeId: string
  calculatedAt: string
  currency: string
  analyzedExpensesCount: number
  criticalDay: string
  criticalCategory: ExpenseCategory
  averageCriticalHour: number
  vulnerabilityScore: number
  estimatedSavings: number
  triggerTime: NudgeTriggerTime
  suggestedMessage: string
  topClusters: RiskCluster[]
  missingRates: string[]
}

export interface NudgeLog {
  id: string
  criticalDay: string
  criticalCategory: ExpenseCategory
  criticalHour: number
  triggerTime: NudgeTriggerTime
  vulnerabilityScore: number
  nudgeMessage: string
  estimatedSaved: number
  currency: string
  outcome: NudgeOutcome
  actualSaved: number | null
  createdAt: string
  resolvedAt: string | null
}

export interface ResolveNudgeInput {
  outcome: ResolveNudgeOutcome
  actualSaved?: number | null
}

export interface NudgeStats {
  totalNudges: number
  pendingCount: number
  avoidedCount: number
  spentCount: number
  dismissedCount: number
  avoidanceRatePct: number
  rescuedCashTotal: number
  currency: string
}

export interface NudgeDashboard {
  goal: NudgeGoal | null
  stats: NudgeStats
  recentNudges: NudgeLog[]
}
