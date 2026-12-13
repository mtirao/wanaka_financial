import { z } from 'zod'
import { EXPENSE_CATEGORIES } from '@/features/expenses/types'

export const nudgeGoalSchema = z.object({
  goalName: z.string().trim().min(1, 'Give your savings goal a name').max(80, 'Keep it under 80 characters'),
  targetAmount: z
    .number({ error: 'Enter a target amount' })
    .positive('Must be more than 0')
    .max(1e12, 'That amount is too large'),
  currentAmount: z
    .number({ error: 'Enter current progress' })
    .min(0, 'Cannot be negative')
    .max(1e12, 'That amount is too large'),
  currency: z.string().length(3, 'Pick a currency'),
  targetCategories: z
    .array(z.enum(EXPENSE_CATEGORIES))
    .min(1, 'Select at least one spending category to monitor'),
  notificationsEnabled: z.boolean(),
})

export type NudgeGoalFormValues = z.infer<typeof nudgeGoalSchema>
