import { z } from 'zod'
import { EXPERIENCE_LEVELS, MARKET_DROP_REACTIONS } from './types'

const wholeNumber = (min: number, max: number, unit: string) =>
  z
    .number({ error: 'Enter a number' })
    .int('Use a whole number')
    .min(min, `At least ${min} ${unit}`)
    .max(max, `At most ${max} ${unit}`)

const money = z
  .number({ error: 'Enter an amount' })
  .max(1e12, 'That amount is too large')
  .refine((n) => Math.round(n * 100) === n * 100, 'Use at most 2 decimal places')

/** Same limits as the backend (see api.ts). */
export const assessmentSchema = z.object({
  capacity: z.object({
    timeHorizonYears: wholeNumber(1, 60, 'years'),
    emergencyFundMonths: wholeNumber(0, 120, 'months'),
    investableAmount: money.refine((n) => n > 0, 'Must be more than 0'),
    monthlyContribution: money.refine((n) => n >= 0, 'Can’t be negative'),
    currency: z.string().length(3, 'Pick a currency'),
  }),
  tolerance: z.object({
    experienceLevel: z.enum(EXPERIENCE_LEVELS, { error: 'Pick your experience' }),
    maxAcceptableLossPct: wholeNumber(0, 100, '%'),
    marketDropReaction: z.enum(MARKET_DROP_REACTIONS, { error: 'Pick what you would do' }),
    esgPreference: z.boolean(),
  }),
})
export type AssessmentFormValues = z.infer<typeof assessmentSchema>
