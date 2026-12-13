import {
  Award,
  CheckCircle2,
  ClipboardList,
  MapPin,
  Package,
  Pencil,
  Plus,
  Search,
  ShoppingCart,
  Store as StoreIcon,
  TrendingDown,
} from 'lucide-react'
import { useState } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router-dom'
import { Button } from '@/components/ui/Button'
import { Card } from '@/components/ui/Card'
import { ErrorState, PageLoader } from '@/components/ui/PageStates'
import { EXPENSE_CATEGORY_META } from '@/features/expenses/categories'
import { useRequireInvestorProfile } from '@/features/investor-profile/gate'
import { BaseCurrencySelect } from '@/features/preferences/BaseCurrencySelect'
import { useBaseCurrency } from '@/features/preferences/hooks'
import { cn } from '@/lib/cn'
import { formatDate, formatMoney } from '@/lib/format'
import { NewShoppingListDialog } from './components/NewShoppingListDialog'
import { ProductDialog } from './components/ProductDialog'
import { StoreDialog } from './components/StoreDialog'
import { useProductPrices, useProducts, useShoppingLists, useStores } from './hooks'
import type { Product, ShoppingListStatus, Store } from './types'
import { formatQuantity, formatUnitPrice, PRICING_UNIT_META, productSubtitle } from './units'

type TabKey = 'lists' | 'stores' | 'prices'

export function ShoppingPage() {
  const [params, setParams] = useSearchParams()
  const rawTab = params.get('tab')
  const tab: TabKey = rawTab === 'stores' || rawTab === 'prices' ? rawTab : 'lists'
  const setTab = (next: TabKey) => setParams(next === 'lists' ? {} : { tab: next }, { replace: true })

  const navigate = useNavigate()
  const guard = useRequireInvestorProfile()
  const [newListOpen, setNewListOpen] = useState(false)
  const [storeDialog, setStoreDialog] = useState<{ open: boolean; store?: Store }>({ open: false })
  const [productDialog, setProductDialog] = useState<{ open: boolean; product?: Product }>({ open: false })

  return (
    <>
      <div className="mb-6 flex flex-wrap items-end justify-between gap-4">
        <div>
          <h1 className="text-2xl font-bold tracking-tight sm:text-3xl">Shopping</h1>
          <p className="mt-1 text-sm text-slate-500 dark:text-slate-400">
            Plan trips by store, track prices per unit or weight, and see where products are cheapest.
          </p>
        </div>
        <div className="flex flex-wrap gap-3">
          <BaseCurrencySelect />
          {tab === 'lists' && (
            <Button onClick={() => guard(() => setNewListOpen(true))}>
              <Plus className="size-4" /> New list
            </Button>
          )}
          {tab === 'stores' && (
            <Button onClick={() => guard(() => setStoreDialog({ open: true }))}>
              <Plus className="size-4" /> Add store
            </Button>
          )}
          {tab === 'prices' && (
            <Button onClick={() => guard(() => setProductDialog({ open: true }))}>
              <Plus className="size-4" /> Add product
            </Button>
          )}
        </div>
      </div>

      <div className="mb-6 inline-flex rounded-xl border border-slate-200 bg-white p-1 dark:border-slate-800 dark:bg-slate-900">
        {(
          [
            { key: 'lists', label: 'Lists & history', icon: ClipboardList },
            { key: 'stores', label: 'Stores', icon: StoreIcon },
            { key: 'prices', label: 'Price compare', icon: TrendingDown },
          ] as const
        ).map(({ key, label, icon: Icon }) => (
          <button
            key={key}
            type="button"
            onClick={() => setTab(key)}
            className={cn(
              'flex items-center gap-2 rounded-lg px-3.5 py-2 text-sm font-medium transition-colors',
              tab === key
                ? 'bg-slate-900 text-white dark:bg-white dark:text-slate-900'
                : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-white',
            )}
          >
            <Icon className="size-4" />
            {label}
          </button>
        ))}
      </div>

      {tab === 'lists' && (
        <ListsTab onNewList={() => guard(() => setNewListOpen(true))} />
      )}
      {tab === 'stores' && (
        <StoresTab
          onAdd={() => guard(() => setStoreDialog({ open: true }))}
          onEdit={(store) => guard(() => setStoreDialog({ open: true, store }))}
        />
      )}
      {tab === 'prices' && (
        <PriceCompareTab
          onAddProduct={() => guard(() => setProductDialog({ open: true }))}
          onEditProduct={(product) => guard(() => setProductDialog({ open: true, product }))}
        />
      )}

      <NewShoppingListDialog
        open={newListOpen}
        onClose={() => setNewListOpen(false)}
        onCreated={(created) => navigate(`/shopping/${created.id}`)}
      />
      <StoreDialog
        open={storeDialog.open}
        store={storeDialog.store}
        onClose={() => setStoreDialog({ open: false })}
      />
      <ProductDialog
        open={productDialog.open}
        product={productDialog.product}
        onClose={() => setProductDialog({ open: false })}
      />
    </>
  )
}

function ListsTab({ onNewList }: { onNewList: () => void }) {
  const [statusFilter, setStatusFilter] = useState<'all' | ShoppingListStatus>('all')
  const [storeFilter, setStoreFilter] = useState('')
  const stores = useStores()
  const lists = useShoppingLists({
    status: statusFilter === 'all' ? undefined : statusFilter,
    storeId: storeFilter || undefined,
  })

  if (lists.isPending) return <PageLoader />
  if (lists.isError) return <ErrorState message={lists.error.message} onRetry={() => lists.refetch()} />

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-3">
        <div className="inline-flex rounded-lg border border-slate-200 bg-white p-0.5 text-xs dark:border-slate-800 dark:bg-slate-900">
          {(['all', 'open', 'completed'] as const).map((s) => (
            <button
              key={s}
              type="button"
              onClick={() => setStatusFilter(s)}
              className={cn(
                'rounded-md px-3 py-1.5 font-medium capitalize transition-colors',
                statusFilter === s
                  ? 'bg-slate-100 text-slate-900 dark:bg-slate-800 dark:text-white'
                  : 'text-slate-500 hover:text-slate-900 dark:text-slate-400',
              )}
            >
              {s === 'all' ? 'All' : s === 'open' ? 'Active' : 'Completed'}
            </button>
          ))}
        </div>
        {(stores.data?.length ?? 0) > 0 && (
          <select
            aria-label="Filter by store"
            value={storeFilter}
            onChange={(e) => setStoreFilter(e.target.value)}
            className="h-8 rounded-lg border border-slate-200 bg-white px-2.5 text-xs font-medium text-slate-700 dark:border-slate-800 dark:bg-slate-900 dark:text-slate-200"
          >
            <option value="">All stores</option>
            {stores.data!.map((s) => (
              <option key={s.id} value={s.id}>
                {s.name}
              </option>
            ))}
          </select>
        )}
      </div>

      {lists.data.length === 0 ? (
        <Card className="flex flex-col items-center border-dashed px-6 py-16 text-center">
          <div className="flex size-14 items-center justify-center rounded-2xl bg-gradient-to-br from-brand-500/15 to-sky-500/15 text-brand-600 dark:text-brand-400">
            <ShoppingCart className="size-7" />
          </div>
          <h2 className="mt-4 text-lg font-semibold">No shopping lists yet</h2>
          <p className="mt-1 max-w-sm text-sm text-slate-500 dark:text-slate-400">
            Create a list for your next store run. Enter actual prices as you shop, then complete it
            to automatically log the expense and build price history.
          </p>
          <Button className="mt-6" onClick={onNewList}>
            <Plus className="size-4" /> New shopping list
          </Button>
        </Card>
      ) : (
        <div className="grid gap-3">
          {lists.data.map((list) => {
            const catMeta = EXPENSE_CATEGORY_META[list.category]
            return (
              <Link key={list.id} to={`/shopping/${list.id}`} className="block">
                <Card className="flex flex-wrap items-center justify-between gap-4 p-4 transition-colors hover:border-brand-500/50 sm:px-6">
                  <div className="min-w-0 flex-1">
                    <div className="flex flex-wrap items-center gap-2">
                      <span className="font-semibold">
                        {list.title ? `${list.store.name} — ${list.title}` : list.store.name}
                      </span>
                      <span
                        className={cn(
                          'inline-flex items-center gap-1 rounded-full px-2 py-0.5 text-xs font-medium',
                          list.status === 'completed'
                            ? 'bg-emerald-50 text-emerald-700 dark:bg-emerald-950/50 dark:text-emerald-300'
                            : 'bg-sky-50 text-sky-700 dark:bg-sky-950/50 dark:text-sky-300',
                        )}
                      >
                        {list.status === 'completed' && <CheckCircle2 className="size-3" />}
                        {list.status === 'completed' ? 'Completed' : 'Open'}
                      </span>
                    </div>
                    <p className="mt-1 flex flex-wrap items-center gap-x-3 gap-y-0.5 text-xs text-slate-500 dark:text-slate-400">
                      <span>{formatDate(list.shoppingDate)}</span>
                      <span>{catMeta.label}</span>
                      <span>
                        {list.purchasedCount}/{list.itemCount} items bought
                      </span>
                      {list.store.address && (
                        <span className="inline-flex items-center gap-1">
                          <MapPin className="size-3" /> {list.store.address}
                        </span>
                      )}
                    </p>
                  </div>
                  <div className="text-right tabular-nums">
                    <p className="text-lg font-semibold">
                      {formatMoney(list.totalAmount, list.currency)}
                    </p>
                    {list.expenseId && (
                      <p className="text-xs text-emerald-600 dark:text-emerald-400">Logged to expenses</p>
                    )}
                  </div>
                </Card>
              </Link>
            )
          })}
        </div>
      )}
    </div>
  )
}

function StoresTab({ onAdd, onEdit }: { onAdd: () => void; onEdit: (store: Store) => void }) {
  const stores = useStores()
  if (stores.isPending) return <PageLoader />
  if (stores.isError) return <ErrorState message={stores.error.message} onRetry={() => stores.refetch()} />

  if (stores.data.length === 0) {
    return (
      <Card className="flex flex-col items-center border-dashed px-6 py-16 text-center">
        <div className="flex size-14 items-center justify-center rounded-2xl bg-gradient-to-br from-brand-500/15 to-sky-500/15 text-brand-600 dark:text-brand-400">
          <StoreIcon className="size-7" />
        </div>
        <h2 className="mt-4 text-lg font-semibold">No stores saved yet</h2>
        <p className="mt-1 max-w-sm text-sm text-slate-500 dark:text-slate-400">
          Save the supermarkets and shops you visit with their addresses to organize lists and
          compare product prices.
        </p>
        <Button className="mt-6" onClick={onAdd}>
          <Plus className="size-4" /> Add store
        </Button>
      </Card>
    )
  }

  return (
    <div className="grid gap-3 sm:grid-cols-2">
      {stores.data.map((store) => (
        <Card key={store.id} className="flex items-start justify-between gap-3 p-4 sm:p-5">
          <div className="min-w-0">
            <p className="font-semibold">{store.name}</p>
            {store.address ? (
              <p className="mt-1 flex items-start gap-1.5 text-sm text-slate-500 dark:text-slate-400">
                <MapPin className="mt-0.5 size-4 shrink-0" />
                <span>{store.address}</span>
              </p>
            ) : (
              <p className="mt-1 text-xs text-slate-400 dark:text-slate-500">No address set</p>
            )}
            {store.latitude !== null && store.longitude !== null && (
              <p className="mt-1 text-xs text-slate-400 tabular-nums dark:text-slate-500">
                Map pin saved ({store.latitude.toFixed(4)}, {store.longitude.toFixed(4)})
              </p>
            )}
          </div>
          <Button
            type="button"
            variant="ghost"
            className="h-8 px-2.5 text-xs"
            onClick={() => onEdit(store)}
          >
            <Pencil className="size-3.5" /> Edit
          </Button>
        </Card>
      ))}
    </div>
  )
}

function PriceCompareTab({
  onAddProduct,
  onEditProduct,
}: {
  onAddProduct: () => void
  onEditProduct: (product: Product) => void
}) {
  const baseCurrency = useBaseCurrency()
  const [query, setQuery] = useState('')
  const [selectedId, setSelectedId] = useState<string | null>(null)
  const products = useProducts(query)
  const activeId = selectedId ?? products.data?.[0]?.id ?? null
  const comparison = useProductPrices(activeId, baseCurrency)

  if (products.isPending) return <PageLoader />
  if (products.isError) return <ErrorState message={products.error.message} onRetry={() => products.refetch()} />

  return (
    <div className="grid items-start gap-6 lg:grid-cols-5">
      <Card className="overflow-hidden lg:col-span-2">
        <div className="border-b border-slate-100 p-4 dark:border-slate-800">
          <div className="relative">
            <Search className="pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-slate-400" />
            <input
              type="search"
              value={query}
              onChange={(e) => setQuery(e.target.value)}
              placeholder="Search products, brands…"
              className="w-full rounded-lg border border-slate-200 bg-white py-2 pl-9 pr-3 text-sm dark:border-slate-700 dark:bg-slate-900"
            />
          </div>
        </div>
        {products.data.length === 0 ? (
          <div className="p-8 text-center">
            <Package className="mx-auto size-8 text-slate-300 dark:text-slate-600" />
            <p className="mt-2 text-sm text-slate-500 dark:text-slate-400">No products found.</p>
            <Button variant="secondary" className="mt-4 text-xs" onClick={onAddProduct}>
              <Plus className="size-3.5" /> Add product
            </Button>
          </div>
        ) : (
          <ul className="divide-y divide-slate-100 dark:divide-slate-800">
            {products.data.map((prod) => {
              const sub = productSubtitle(prod)
              const selected = prod.id === activeId
              return (
                <li key={prod.id} className="flex items-center">
                  <button
                    type="button"
                    onClick={() => setSelectedId(prod.id)}
                    className={cn(
                      'min-w-0 flex-1 px-4 py-3 text-left transition-colors',
                      selected
                        ? 'bg-brand-50/70 dark:bg-emerald-950/30'
                        : 'hover:bg-slate-50 dark:hover:bg-slate-800/40',
                    )}
                  >
                    <p className="truncate font-medium">{prod.name}</p>
                    <p className="truncate text-xs text-slate-500 dark:text-slate-400">
                      {[sub, PRICING_UNIT_META[prod.defaultUnit].short].filter(Boolean).join(' · ')}
                    </p>
                  </button>
                  <button
                    type="button"
                    aria-label={`Edit ${prod.name}`}
                    onClick={() => onEditProduct(prod)}
                    className="mr-2 rounded-lg p-2 text-slate-400 hover:bg-slate-100 hover:text-slate-700 dark:hover:bg-slate-800"
                  >
                    <Pencil className="size-3.5" />
                  </button>
                </li>
              )
            })}
          </ul>
        )}
      </Card>

      <div className="space-y-4 lg:col-span-3">
        {!activeId ? (
          <Card className="p-8 text-center text-sm text-slate-500 dark:text-slate-400">
            Select a product to compare historical prices across stores.
          </Card>
        ) : comparison.isPending ? (
          <PageLoader />
        ) : comparison.isError ? (
          <ErrorState message={comparison.error.message} onRetry={() => comparison.refetch()} />
        ) : (
          <>
            <Card className="p-5 sm:p-6">
              <div className="flex flex-wrap items-start justify-between gap-2">
                <div>
                  <h2 className="text-lg font-semibold">{comparison.data.product.name}</h2>
                  {productSubtitle(comparison.data.product) && (
                    <p className="text-sm text-slate-500 dark:text-slate-400">
                      {productSubtitle(comparison.data.product)}
                    </p>
                  )}
                </div>
                <span className="rounded-full bg-slate-100 px-2.5 py-1 text-xs font-medium text-slate-600 dark:bg-slate-800 dark:text-slate-300">
                  Normalized per {comparison.data.normalizedUnit} ({comparison.data.currency})
                </span>
              </div>

              {comparison.data.stores.length === 0 ? (
                <p className="mt-4 text-sm text-slate-500 dark:text-slate-400">
                  No completed purchases recorded for this product yet. Complete a shopping list
                  containing this product with a price to start comparing stores.
                </p>
              ) : (
                <>
                  <div className="mt-4 rounded-xl border border-emerald-200 bg-emerald-50/70 p-4 dark:border-emerald-900/60 dark:bg-emerald-950/30">
                    <p className="flex items-center gap-1.5 text-xs font-semibold uppercase tracking-wide text-emerald-700 dark:text-emerald-400">
                      <Award className="size-4" /> Cheapest store
                    </p>
                    <p className="mt-1 text-xl font-bold">
                      {comparison.data.stores[0].store.name} —{' '}
                      <span className="tabular-nums">
                        {formatUnitPrice(
                          comparison.data.stores[0].latestNormalizedPrice,
                          comparison.data.currency,
                          comparison.data.normalizedUnit,
                        )}
                      </span>
                    </p>
                    {comparison.data.stores[0].store.address && (
                      <p className="mt-0.5 text-xs text-slate-600 dark:text-slate-300">
                        {comparison.data.stores[0].store.address}
                      </p>
                    )}
                  </div>

                  <div className="mt-5 overflow-x-auto">
                    <table className="w-full text-left text-sm">
                      <thead className="border-b border-slate-100 text-xs text-slate-500 dark:border-slate-800 dark:text-slate-400">
                        <tr>
                          <th className="pb-2 font-medium">Store</th>
                          <th className="pb-2 text-right font-medium">Latest</th>
                          <th className="pb-2 text-right font-medium">Best</th>
                          <th className="pb-2 text-right font-medium">Avg</th>
                          <th className="pb-2 text-right font-medium">Last bought</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-slate-100 tabular-nums dark:divide-slate-800">
                        {comparison.data.stores.map((row) => (
                          <tr key={row.store.id}>
                            <td className="py-2.5 pr-3">
                              <p className="font-medium">{row.store.name}</p>
                              <p className="text-xs text-slate-500 dark:text-slate-400">
                                {row.observationCount} {row.observationCount === 1 ? 'trip' : 'trips'} · last{' '}
                                {formatUnitPrice(
                                  row.latestUnitPrice,
                                  row.latestCurrency,
                                  PRICING_UNIT_META[row.latestUnit].short,
                                )}
                              </p>
                            </td>
                            <td className="py-2.5 text-right font-semibold">
                              {formatUnitPrice(
                                row.latestNormalizedPrice,
                                comparison.data.currency,
                                comparison.data.normalizedUnit,
                              )}
                            </td>
                            <td className="py-2.5 text-right text-slate-600 dark:text-slate-300">
                              {formatMoney(row.minNormalizedPrice, comparison.data.currency)}
                            </td>
                            <td className="py-2.5 text-right text-slate-600 dark:text-slate-300">
                              {formatMoney(row.avgNormalizedPrice, comparison.data.currency)}
                            </td>
                            <td className="py-2.5 text-right text-xs text-slate-500 dark:text-slate-400">
                              {formatDate(row.lastPurchasedAt)}
                            </td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>

                  <div className="mt-5 border-t border-slate-100 pt-4 dark:border-slate-800">
                    <h3 className="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                      Recent purchase history
                    </h3>
                    <ul className="mt-2 divide-y divide-slate-100 text-sm dark:divide-slate-800">
                      {comparison.data.stores
                        .flatMap((s) => s.observations.map((o) => ({ store: s.store, obs: o })))
                        .sort((a, b) => b.obs.date.localeCompare(a.obs.date))
                        .slice(0, 10)
                        .map(({ store, obs }) => (
                          <li
                            key={`${obs.shoppingListId}-${obs.date}-${obs.unitPrice}`}
                            className="flex items-center justify-between gap-3 py-2"
                          >
                            <div className="min-w-0">
                              <Link
                                to={`/shopping/${obs.shoppingListId}`}
                                className="font-medium hover:text-brand-600 dark:hover:text-brand-400"
                              >
                                {store.name}
                              </Link>
                              <p className="text-xs text-slate-500 dark:text-slate-400">
                                {formatDate(obs.date)} · {formatQuantity(obs.quantity, obs.unit)} @{' '}
                                {formatUnitPrice(
                                  obs.unitPrice,
                                  obs.currency,
                                  PRICING_UNIT_META[obs.unit].short,
                                )}
                              </p>
                            </div>
                            <div className="text-right tabular-nums">
                              <p className="font-medium">{formatMoney(obs.totalPrice, obs.currency)}</p>
                              <p className="text-xs text-slate-500 dark:text-slate-400">
                                {formatUnitPrice(
                                  obs.normalizedUnitPrice,
                                  comparison.data.currency,
                                  comparison.data.normalizedUnit,
                                )}
                              </p>
                            </div>
                          </li>
                        ))}
                    </ul>
                  </div>
                </>
              )}

              {comparison.data.missingRates.length > 0 && (
                <p className="mt-3 text-xs text-amber-700 dark:text-amber-300">
                  Excluded observations in {comparison.data.missingRates.join(', ')} (no FX rate).
                </p>
              )}
            </Card>
          </>
        )}
      </div>
    </div>
  )
}
