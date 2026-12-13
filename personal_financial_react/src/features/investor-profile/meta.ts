import type { AllocationTarget, ExperienceLevel, MarketDropReaction, RiskTier } from './types'

export const RISK_TIER_META: Record<RiskTier, { label: string; description: string; from: number }> = {
  conservative: {
    label: 'Conservative',
    description: 'Protecting what you have matters most. Expect steady, modest growth with small swings.',
    from: 0,
  },
  moderate: {
    label: 'Moderate',
    description: 'Mostly stability, with some growth. Short-term drops should stay limited.',
    from: 20,
  },
  balanced: {
    label: 'Balanced',
    description: 'An even trade-off between growth and stability; ups and downs along the way.',
    from: 40,
  },
  growth: {
    label: 'Growth',
    description: 'Long-term growth comes first, accepting noticeable drops along the way.',
    from: 60,
  },
  aggressive: {
    label: 'Aggressive',
    description: 'Maximum long-term growth, riding out large and frequent swings.',
    from: 80,
  },
}

export const EXPERIENCE_META: Record<ExperienceLevel, { label: string; description: string }> = {
  beginner: { label: 'Beginner', description: 'New to investing' },
  intermediate: { label: 'Intermediate', description: 'Some funds or shares' },
  advanced: { label: 'Advanced', description: 'Years of active investing' },
}

export const REACTION_META: Record<MarketDropReaction, { label: string; description: string }> = {
  sell_everything: { label: 'Sell everything', description: 'Get out before it gets worse' },
  sell_some: { label: 'Sell some', description: 'Reduce the risk a little' },
  hold: { label: 'Hold and wait', description: 'Stay put until it recovers' },
  buy_more: { label: 'Buy more', description: 'Prices are on sale' },
}

export const ALLOCATION_CLASSES: ReadonlyArray<{
  key: keyof AllocationTarget
  label: string
  description: string
}> = [
  { key: 'equitiesPct', label: 'Equities', description: 'Shares and stock funds' },
  { key: 'fixedIncomePct', label: 'Fixed income', description: 'Bonds and bond funds' },
  { key: 'alternativesPct', label: 'Alternatives', description: 'Real estate, commodities, crypto' },
  { key: 'cashPct', label: 'Cash', description: 'Savings and money market' },
]
