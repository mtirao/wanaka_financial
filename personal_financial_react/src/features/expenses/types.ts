export const EXPENSE_CATEGORIES = [
  'groceries',
  'dining',
  'transportation',
  'entertainment',
  'fitness',
  'housing',
  'utilities',
  'health',
  'shopping',
  'education',
  'travel',
  'other',
] as const
export type ExpenseCategory = (typeof EXPENSE_CATEGORIES)[number]

export interface Expense {
  id: string
  /** Day the money was spent (YYYY-MM-DD, local). */
  date: string
  /** Optional local time-of-day (HH:MM, 24-hour) used by behavioral nudge analysis. */
  spentTime?: string | null
  /** Positive amount spent, in `currency`. */
  amount: number
  currency: string
  category: ExpenseCategory
  description: string | null
  /** Present when this expense was created by completing a shopping list. */
  shoppingListId?: string | null
  createdAt: string
  updatedAt: string
}

export interface ExpenseInput {
  date: string
  spentTime?: string | null
  amount: number
  currency: string
  category: ExpenseCategory
  description: string | null
}
