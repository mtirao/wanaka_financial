import type { AllocationTarget, FinancialCapacity, RiskTier, RiskTolerance } from './types'

/**
 * Same rules as the backend's `InvestorScoring` — used only by the in-browser mock; with the
 * real backend the score always comes from the server.
 */
export function evaluate(capacity: FinancialCapacity, tolerance: RiskTolerance) {
  const capacityScore = Math.max(
    0,
    Math.min(100, Math.min(60, capacity.timeHorizonYears * 4) + Math.min(40, capacity.emergencyFundMonths * 6)),
  )
  const experiencePts = { beginner: 10, intermediate: 25, advanced: 40 }[tolerance.experienceLevel]
  const reactionPts = { sell_everything: 0, sell_some: 15, hold: 35, buy_more: 60 }[tolerance.marketDropReaction]
  const toleranceScore = Math.min(100, experiencePts + reactionPts)
  const riskScore = Math.min(capacityScore, toleranceScore)
  const riskTier = scoreToTier(riskScore)
  return { capacityScore, toleranceScore, riskScore, riskTier, targetAllocation: ALLOCATIONS[riskTier] }
}

function scoreToTier(score: number): RiskTier {
  if (score < 20) return 'conservative'
  if (score < 40) return 'moderate'
  if (score < 60) return 'balanced'
  if (score < 80) return 'growth'
  return 'aggressive'
}

const ALLOCATIONS: Record<RiskTier, AllocationTarget> = {
  conservative: { equitiesPct: 20, fixedIncomePct: 55, alternativesPct: 0, cashPct: 25 },
  moderate: { equitiesPct: 40, fixedIncomePct: 45, alternativesPct: 5, cashPct: 10 },
  balanced: { equitiesPct: 60, fixedIncomePct: 30, alternativesPct: 5, cashPct: 5 },
  growth: { equitiesPct: 80, fixedIncomePct: 15, alternativesPct: 5, cashPct: 0 },
  aggressive: { equitiesPct: 90, fixedIncomePct: 0, alternativesPct: 10, cashPct: 0 },
}
