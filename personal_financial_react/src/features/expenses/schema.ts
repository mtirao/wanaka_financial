import { z } from 'zod'
import { todayIso } from '@/lib/format'
import { EXPENSE_CATEGORIES } from './types'

export const expenseSchema = z.object({
  amount: z
    .number({ error: 'Enter an amount' })
    .positive('Must be more than 0')
    .max(1e12, 'That amount is too large'),
  currency: z.string().length(3, 'Pick a currency'),
  category: z.enum(EXPENSE_CATEGORIES, { error: 'Pick a category' }),
  date: z
    .string()
    .regex(/^\d{4}-\d{2}-\d{2}$/, 'Pick a date')
    .refine((date) => date <= todayIso(), 'Date can’t be in the future'),
  spentTime: z
    .string()
    .trim()
    .refine((v) => v === '' || /^([01]\d|2[0-3]):[0-5]\d$/.test(v), 'Use HH:MM (24-hour)'),
  description: z.string().trim().max(120, 'Keep it under 120 characters'),
})
export type ExpenseFormValues = z.infer<typeof expenseSchema>
