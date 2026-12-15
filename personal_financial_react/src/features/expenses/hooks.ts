import { keepPreviousData, useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { NET_WORTH_KEY } from '@/features/assets/hooks'
import { expensesApi } from './api'
import type { ExpenseInput } from './types'

export const expenseKeys = {
  all: ['expenses'] as const,
  range: (from: string, to: string) => ['expenses', from, to] as const,
}

/** Expenses dated within [from, to] (inclusive). Keeps showing the old range while a new one loads. */
export function useExpenses(from: string, to: string) {
  return useQuery({
    queryKey: expenseKeys.range(from, to),
    queryFn: () => expensesApi.list(from, to),
    placeholderData: keepPreviousData,
  })
}

function useInvalidateExpenses() {
  const queryClient = useQueryClient()
  return () => {
    queryClient.invalidateQueries({ queryKey: expenseKeys.all })
    queryClient.invalidateQueries({ queryKey: NET_WORTH_KEY })
  }
}

export function useCreateExpense() {
  const invalidate = useInvalidateExpenses()
  return useMutation({ mutationFn: expensesApi.create, onSuccess: invalidate })
}

export function useUpdateExpense(id: string) {
  const invalidate = useInvalidateExpenses()
  return useMutation({
    mutationFn: (input: ExpenseInput) => expensesApi.update(id, input),
    onSuccess: invalidate,
  })
}

export function useDeleteExpense(id: string) {
  const invalidate = useInvalidateExpenses()
  return useMutation({ mutationFn: () => expensesApi.remove(id), onSuccess: invalidate })
}
