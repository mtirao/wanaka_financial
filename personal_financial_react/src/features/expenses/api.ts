import { http, request } from '@/lib/http'
import { isMockApi } from '@/lib/mock'
import { mockExpensesApi } from './mockApi'
import type { Expense, ExpenseInput } from './types'

/**
 * Backend contract (wanaka_personal_financial; session cookie, 401 when missing; also
 * GET /expenses/:id and PUT; validation errors are 422 VALIDATION_FAILED with per-field messages):
 * Creating or changing (POST/PUT/PATCH) needs an investor profile assessed in the last year,
 * else 403 INVESTOR_PROFILE_REQUIRED | INVESTOR_PROFILE_EXPIRED (see investor-profile/policy.ts).
 *   GET    /expenses?from=YYYY-MM-DD&to=YYYY-MM-DD  -> 200 Expense[] (inclusive range; newest date first)
 *   POST   /expenses                                ExpenseInput -> 201 Expense
 *   PATCH  /expenses/:id                            ExpenseInput -> 200 Expense | 404
 *   DELETE /expenses/:id                            -> 204 | 404
 */
export interface ExpensesApi {
  list(from: string, to: string): Promise<Expense[]>
  create(input: ExpenseInput): Promise<Expense>
  update(id: string, input: ExpenseInput): Promise<Expense>
  remove(id: string): Promise<void>
}

const httpExpensesApi: ExpensesApi = {
  list: (from, to) => request(http.get<Expense[]>('/expenses', { params: { from, to } })),
  create: (input) => request(http.post<Expense>('/expenses', input)),
  update: (id, input) => request(http.patch<Expense>(`/expenses/${id}`, input)),
  remove: (id) => request(http.delete<void>(`/expenses/${id}`)),
}

export const expensesApi: ExpensesApi = isMockApi ? mockExpensesApi : httpExpensesApi
