import { allAssets, load, newestFirst } from '@/features/assets/mockApi'
import { assetTotalValue } from '@/features/assets/schema'
import type { Valuation } from '@/features/assets/types'
import { loadExpenses } from '@/features/expenses/mockApi'
import { convert, sampleRates } from '@/features/fx/api'
import { mockDelay } from '@/lib/mock'
import type { CategoryTotal, NetWorthApi, NetWorthPoint } from './api'

/** In-browser version of GET /net-worth, computed from the mock assets and expenses stores. */
export const mockNetWorthApi: NetWorthApi = {
  async get(currency) {
    await mockDelay()
    const db = load()
    const fx = sampleRates(currency)
    const missing = new Set<string>()

    const items = allAssets(db).flatMap((asset) => {
      // Converting via a factor keeps history conversion consistent with current totals.
      const factor = convert(1, asset.currency, fx)
      if (factor === null) {
        missing.add(asset.currency)
        return []
      }
      const history = newestFirst(db.valuations.filter((v) => v.assetId === asset.id))
      return [{ asset, factor, history }]
    })

    const convertedExpenses = loadExpenses().flatMap((expense) => {
      const factor = convert(1, expense.currency, fx)
      if (factor === null) {
        missing.add(expense.currency)
        return []
      }
      return [{ date: expense.date, amount: expense.amount * factor }]
    })

    // Current totals and per-category breakdown.
    let totalAssets = 0
    let totalLiabilities = 0
    const categories = new Map<string, CategoryTotal>()
    for (const { asset, factor } of items) {
      const value = assetTotalValue(asset, asset.currentValue) * factor
      if (asset.kind === 'asset') totalAssets += value
      else totalLiabilities += value
      const entry = categories.get(asset.category) ?? {
        kind: asset.kind,
        category: asset.category,
        value: 0,
        count: 0,
      }
      entry.value += value
      entry.count += 1
      categories.set(asset.category, entry)
    }

    const totalExpenses = convertedExpenses.reduce((sum, e) => sum + e.amount, 0)

    // History: one point per distinct valuation or expense date.
    const valueOn = (history: Valuation[], date: string) =>
      history.find((v) => v.valuedAt <= date)?.value ?? 0
    const dates = [
      ...new Set([
        ...items.flatMap((i) => i.history.map((v) => v.valuedAt)),
        ...convertedExpenses.map((e) => e.date),
      ]),
    ].sort()
    const history: NetWorthPoint[] = dates.map((date) => {
      let assets = 0
      let liabilities = 0
      for (const { asset, factor, history: valuations } of items) {
        const value = assetTotalValue(asset, valueOn(valuations, date)) * factor
        if (asset.kind === 'asset') assets += value
        else liabilities += value
      }
      const expenses = convertedExpenses
        .filter((e) => e.date <= date)
        .reduce((sum, e) => sum + e.amount, 0)
      return { date, assets, liabilities, expenses, netWorth: assets - liabilities - expenses }
    })

    return {
      currency,
      asOf: dates.at(-1) ?? null,
      totalAssets,
      totalLiabilities,
      totalExpenses,
      netWorth: totalAssets - totalLiabilities - totalExpenses,
      assetCount: items.filter((i) => i.asset.kind === 'asset').length,
      liabilityCount: items.filter((i) => i.asset.kind === 'liability').length,
      expenseCount: convertedExpenses.length,
      byCategory: [...categories.values()].sort((a, b) => b.value - a.value),
      history,
      missingRates: [...missing],
      fx: { asOf: fx.asOf, source: fx.source },
    }
  },
}
