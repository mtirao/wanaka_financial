import { z } from 'zod'
import { EXPENSE_CATEGORIES } from '@/features/expenses/types'
import { PRICING_UNITS } from './types'

export const storeSchema = z.object({
  name: z.string().trim().min(1, 'Enter a store name').max(80, 'Keep it under 80 characters'),
  address: z.string().trim().max(300, 'Keep it under 300 characters').optional(),
})
export type StoreFormValues = z.infer<typeof storeSchema>

export const productSchema = z.object({
  name: z.string().trim().min(1, 'Enter a product name').max(120, 'Keep it under 120 characters'),
  brand: z.string().trim().max(80, 'Keep it under 80 characters').optional(),
  presentation: z.string().trim().max(80, 'Keep it under 80 characters').optional(),
  defaultUnit: z.enum(PRICING_UNITS),
})
export type ProductFormValues = z.infer<typeof productSchema>

export const shoppingListSchema = z.object({
  storeId: z.string().min(1, 'Choose a store'),
  title: z.string().trim().max(120, 'Keep it under 120 characters').optional(),
  shoppingDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/, 'Pick a date'),
  currency: z.string().regex(/^[A-Z]{3}$/, 'Pick a currency'),
  category: z.enum(EXPENSE_CATEGORIES),
  notes: z.string().trim().max(500, 'Keep it under 500 characters').optional(),
})
export type ShoppingListFormValues = z.infer<typeof shoppingListSchema>
