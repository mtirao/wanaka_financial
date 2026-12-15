import { ApiError } from '@/lib/http'
import { mockDelay, newId } from '@/lib/mock'
import { requireCurrentMockProfile } from '@/features/investor-profile/mockStore'
import type { ExpensesApi } from './api'
import type { Expense } from './types'

/** In-browser stand-in for the backend's /expenses endpoints, persisted in localStorage. */

const STORAGE_KEY = 'pf.mock.expenses'

export function loadExpenses(): Expense[] {
  try {
    const raw = localStorage.getItem(STORAGE_KEY)
    if (raw) return JSON.parse(raw) as Expense[]
  } catch {
    // fall through to an empty list
  }
  return []
}

function load(): Expense[] {
  return loadExpenses()
}

function save(expenses: Expense[]) {
  localStorage.setItem(STORAGE_KEY, JSON.stringify(expenses))
}

export const mockExpensesApi: ExpensesApi = {
  async list(from, to) {
    await mockDelay()
    return load()
      .filter((e) => e.date >= from && e.date <= to)
      .sort((a, b) => b.date.localeCompare(a.date) || b.createdAt.localeCompare(a.createdAt))
  },

  async create(input) {
    await mockDelay(400)
    requireCurrentMockProfile()
    const now = new Date().toISOString()
    const expense: Expense = {
      ...input,
      id: newId('exp'),
      shoppingListId: null,
      createdAt: now,
      updatedAt: now,
    }
    save([...load(), expense])
    return expense
  },

  async update(id, input) {
    await mockDelay(400)
    requireCurrentMockProfile()
    const expenses = load()
    const index = expenses.findIndex((e) => e.id === id)
    if (index === -1) throw new ApiError('Expense not found', 404)
    const updated = { ...expenses[index], ...input, updatedAt: new Date().toISOString() }
    expenses[index] = updated
    save(expenses)
    return updated
  },

  async remove(id) {
    await mockDelay()
    const expenses = load()
    if (!expenses.some((e) => e.id === id)) throw new ApiError('Expense not found', 404)
    save(expenses.filter((e) => e.id !== id))
  },
}
