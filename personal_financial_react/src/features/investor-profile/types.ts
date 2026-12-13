export const EXPERIENCE_LEVELS = ['beginner', 'intermediate', 'advanced'] as const
export type ExperienceLevel = (typeof EXPERIENCE_LEVELS)[number]

/** "If your investments dropped 20% in a month, you would…" */
export const MARKET_DROP_REACTIONS = ['sell_everything', 'sell_some', 'hold', 'buy_more'] as const
export type MarketDropReaction = (typeof MARKET_DROP_REACTIONS)[number]

/** Ordered from least to most risk. */
export const RISK_TIERS = ['conservative', 'moderate', 'balanced', 'growth', 'aggressive'] as const
export type RiskTier = (typeof RISK_TIERS)[number]

/** Objective side: how much risk the user can afford. */
export interface FinancialCapacity {
  timeHorizonYears: number
  /** Months of expenses saved for emergencies. */
  emergencyFundMonths: number
  investableAmount: number
  monthlyContribution: number
  /** Currency of the two amounts. */
  currency: string
}

/** Subjective side: how much risk the user is willing to take. */
export interface RiskTolerance {
  experienceLevel: ExperienceLevel
  maxAcceptableLossPct: number
  marketDropReaction: MarketDropReaction
  esgPreference: boolean
}

/** Whole percents, summing to 100. */
export interface AllocationTarget {
  equitiesPct: number
  fixedIncomePct: number
  alternativesPct: number
  cashPct: number
}

export interface AssessmentInput {
  capacity: FinancialCapacity
  tolerance: RiskTolerance
}

export interface InvestorProfile extends AssessmentInput {
  /** 0–100 each; riskScore = min(capacityScore, toleranceScore). */
  capacityScore: number
  toleranceScore: number
  riskScore: number
  riskTier: RiskTier
  targetAllocation: AllocationTarget
  /** ISO timestamps. `updatedAt` = the last assessment. */
  createdAt: string
  updatedAt: string
  /** One year after `updatedAt`: the assessment must be retaken by then. */
  reviewDueAt: string
  /** `reviewDueAt` has passed: new information is refused until the assessment is retaken. */
  reviewRequired: boolean
}
