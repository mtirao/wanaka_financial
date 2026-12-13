import {
  ArrowLeft,
  CheckCircle2,
  MapPin,
  Pencil,
  Plus,
  Receipt,
  RotateCcw,
  Trash2,
} from 'lucide-react'
import { useState } from 'react'
import { Link, useNavigate, useParams } from 'react-router-dom'
import { Alert } from '@/components/ui/Alert'
import { Button } from '@/components/ui/Button'
import { Card } from '@/components/ui/Card'
import { Dialog } from '@/components/ui/Dialog'
import { ErrorState, PageLoader } from '@/components/ui/PageStates'
import { EXPENSE_CATEGORY_META } from '@/features/expenses/categories'
import { useRequireInvestorProfile } from '@/features/investor-profile/gate'
import { formatDate, formatMoney } from '@/lib/format'
import { NewShoppingListDialog } from './components/NewShoppingListDialog'
import { ProductDialog } from './components/ProductDialog'
import { ShoppingItemRow } from './components/ShoppingItemRow'
import {
  useAddShoppingItem,
  useCompleteShoppingList,
  useDeleteShoppingList,
  useProducts,
  useReopenShoppingList,
  useShoppingList,
} from './hooks'
import { PRICING_UNITS, type PricingUnit, type Product } from './types'
import { PRICING_UNIT_META, productSubtitle } from './units'

export function ShoppingListDetailPage() {
  const { listId = '' } = useParams()
  const navigate = useNavigate()
  const guard = useRequireInvestorProfile()

  const listQuery = useShoppingList(listId)
  const products = useProducts()
  const addItem = useAddShoppingItem(listId)
  const complete = useCompleteShoppingList(listId)
  const reopen = useReopenShoppingList(listId)
  const deleteList = useDeleteShoppingList()

  const [selectedProductId, setSelectedProductId] = useState('')
  const [itemUnit, setItemUnit] = useState<PricingUnit>('unit')
  const [itemQty, setItemQty] = useState('1')
  const [itemPrice, setItemPrice] = useState('')
  const [editListOpen, setEditListOpen] = useState(false)
  const [productDialogOpen, setProductDialogOpen] = useState(false)
  const [deleteDialogOpen, setDeleteDialogOpen] = useState(false)
  const [alsoDeleteExpense, setAlsoDeleteExpense] = useState(false)

  if (listQuery.isPending) return <PageLoader />
  if (listQuery.isError) {
    return <ErrorState message={listQuery.error.message} onRetry={() => listQuery.refetch()} />
  }

  const list = listQuery.data
  const catMeta = EXPENSE_CATEGORY_META[list.category]
  const unchecked = list.items.filter((i) => !i.purchased)
  const purchased = list.items.filter((i) => i.purchased)

  const handleSelectProduct = (prodId: string) => {
    setSelectedProductId(prodId)
    const found = products.data?.find((p) => p.id === prodId)
    if (found) setItemUnit(found.defaultUnit)
  }

  const handleAddItem = (e: React.FormEvent) => {
    e.preventDefault()
    if (!selectedProductId) return
    const qty = Number(itemQty)
    if (!(qty > 0)) return
    const parsedPrice = itemPrice.trim() === '' ? null : Number(itemPrice)
    guard(() => {
      addItem.mutate(
        {
          productId: selectedProductId,
          unit: itemUnit,
          quantity: qty,
          unitPrice: parsedPrice !== null && !Number.isNaN(parsedPrice) ? parsedPrice : null,
          purchased: parsedPrice !== null && !Number.isNaN(parsedPrice),
        },
        {
          onSuccess: () => {
            setSelectedProductId('')
            setItemQty('1')
            setItemPrice('')
          },
        },
      )
    })
  }

  const handleProductCreated = (prod: Product) => {
    setSelectedProductId(prod.id)
    setItemUnit(prod.defaultUnit)
  }

  const actionError =
    complete.isError
      ? complete.error.message
      : reopen.isError
        ? reopen.error.message
        : addItem.isError
          ? addItem.error.message
          : deleteList.isError
            ? deleteList.error.message
            : undefined

  return (
    <div className="space-y-6">
      <div>
        <Link
          to="/shopping"
          className="inline-flex items-center gap-1.5 text-sm font-medium text-slate-500 hover:text-slate-900 dark:text-slate-400 dark:hover:text-white"
        >
          <ArrowLeft className="size-4" /> Back to shopping
        </Link>
        <div className="mt-3 flex flex-wrap items-start justify-between gap-4">
          <div>
            <div className="flex flex-wrap items-center gap-2.5">
              <h1 className="text-2xl font-bold tracking-tight sm:text-3xl">
                {list.title ? `${list.store.name} — ${list.title}` : list.store.name}
              </h1>
              <span
                className={
                  list.status === 'completed'
                    ? 'inline-flex items-center gap-1 rounded-full bg-emerald-50 px-2.5 py-0.5 text-xs font-semibold text-emerald-700 dark:bg-emerald-950/50 dark:text-emerald-300'
                    : 'rounded-full bg-sky-50 px-2.5 py-0.5 text-xs font-semibold text-sky-700 dark:bg-sky-950/50 dark:text-sky-300'
                }
              >
                {list.status === 'completed' ? 'Completed' : 'Open'}
              </span>
            </div>
            <p className="mt-1 flex flex-wrap items-center gap-x-3 gap-y-1 text-sm text-slate-500 dark:text-slate-400">
              <span>{formatDate(list.shoppingDate)}</span>
              <span>{catMeta.label}</span>
              <span>{list.currency}</span>
              {list.store.address && (
                <span className="inline-flex items-center gap-1">
                  <MapPin className="size-3.5" /> {list.store.address}
                </span>
              )}
            </p>
            {list.expenseId && (
              <p className="mt-1.5 inline-flex items-center gap-1.5 text-xs font-medium text-emerald-700 dark:text-emerald-400">
                <Receipt className="size-3.5" />
                Linked to expense on{' '}
                <Link to={`/expenses?month=${list.shoppingDate.slice(0, 7)}`} className="underline">
                  Expenses ({list.shoppingDate.slice(0, 7)})
                </Link>
              </p>
            )}
          </div>
          <div className="flex flex-wrap gap-2">
            <Button
              variant="secondary"
              className="h-9 px-3 text-sm"
              onClick={() => guard(() => setEditListOpen(true))}
            >
              <Pencil className="size-4" /> Edit list
            </Button>
            <Button
              variant="ghost"
              className="h-9 px-3 text-sm text-rose-600 hover:text-rose-700 dark:text-rose-400"
              onClick={() => setDeleteDialogOpen(true)}
            >
              <Trash2 className="size-4" /> Delete
            </Button>
          </div>
        </div>
      </div>

      {actionError && <Alert>{actionError}</Alert>}

      <Card className="p-4 sm:p-5">
        <form onSubmit={handleAddItem} className="space-y-3">
          <div className="flex items-center justify-between gap-2">
            <h2 className="text-sm font-semibold">Add item to list</h2>
            <Button
              type="button"
              variant="ghost"
              className="h-7 px-2 text-xs"
              onClick={() => guard(() => setProductDialogOpen(true))}
            >
              <Plus className="size-3.5" /> New product
            </Button>
          </div>
          <div className="grid gap-2.5 sm:grid-cols-12">
            <select
              aria-label="Product"
              value={selectedProductId}
              onChange={(e) => handleSelectProduct(e.target.value)}
              className="h-10 rounded-xl border border-slate-200 bg-white px-3 text-sm sm:col-span-5 dark:border-slate-700 dark:bg-slate-900"
            >
              <option value="">
                {products.data?.length ? 'Select a product…' : 'Create a product first…'}
              </option>
              {(products.data ?? []).map((p) => {
                const sub = productSubtitle(p)
                return (
                  <option key={p.id} value={p.id}>
                    {sub ? `${p.name} (${sub})` : p.name}
                  </option>
                )
              })}
            </select>
            <input
              type="number"
              step="0.001"
              min="0.001"
              aria-label="Quantity or weight"
              value={itemQty}
              onChange={(e) => setItemQty(e.target.value)}
              placeholder="Qty"
              className="h-10 rounded-xl border border-slate-200 bg-white px-3 text-sm tabular-nums sm:col-span-2 dark:border-slate-700 dark:bg-slate-900"
            />
            <select
              aria-label="Pricing unit"
              value={itemUnit}
              onChange={(e) => setItemUnit(e.target.value as PricingUnit)}
              className="h-10 rounded-xl border border-slate-200 bg-white px-2.5 text-sm sm:col-span-2 dark:border-slate-700 dark:bg-slate-900"
            >
              {PRICING_UNITS.map((u) => (
                <option key={u} value={u}>
                  {PRICING_UNIT_META[u].short}
                </option>
              ))}
            </select>
            <input
              type="number"
              step="0.0001"
              min="0"
              aria-label={`Price per ${PRICING_UNIT_META[itemUnit].short}`}
              value={itemPrice}
              onChange={(e) => setItemPrice(e.target.value)}
              placeholder={`Price/${PRICING_UNIT_META[itemUnit].short}`}
              className="h-10 rounded-xl border border-slate-200 bg-white px-3 text-sm tabular-nums sm:col-span-2 dark:border-slate-700 dark:bg-slate-900"
            />
            <Button
              type="submit"
              className="h-10 sm:col-span-1"
              disabled={!selectedProductId}
              loading={addItem.isPending}
              aria-label="Add item"
            >
              <Plus className="size-4" />
            </Button>
          </div>
        </form>
      </Card>

      <Card className="overflow-hidden">
        <div className="flex items-center justify-between border-b border-slate-100 px-4 py-3 sm:px-6 dark:border-slate-800">
          <h2 className="font-semibold">
            Items ({list.purchasedCount}/{list.itemCount} purchased)
          </h2>
          <span className="text-base font-semibold tabular-nums">
            {formatMoney(list.totalAmount, list.currency)}
          </span>
        </div>

        {list.items.length === 0 ? (
          <p className="px-6 py-10 text-center text-sm text-slate-500 dark:text-slate-400">
            No items on this list yet. Pick a product above (or create a new one) to start building
            your shopping list.
          </p>
        ) : (
          <>
            {unchecked.length > 0 && (
              <ul className="divide-y divide-slate-100 dark:divide-slate-800">
                {unchecked.map((item) => (
                  <ShoppingItemRow
                    key={item.id}
                    listId={list.id}
                    currency={list.currency}
                    item={item}
                    currentStoreId={list.store.id}
                  />
                ))}
              </ul>
            )}
            {purchased.length > 0 && (
              <div>
                <div className="border-y border-slate-100 bg-slate-50 px-4 py-1.5 text-xs font-medium text-slate-500 sm:px-6 dark:border-slate-800 dark:bg-slate-800/40 dark:text-slate-400">
                  Purchased ({purchased.length})
                </div>
                <ul className="divide-y divide-slate-100 dark:divide-slate-800">
                  {purchased.map((item) => (
                    <ShoppingItemRow
                      key={item.id}
                      listId={list.id}
                      currency={list.currency}
                      item={item}
                      currentStoreId={list.store.id}
                    />
                  ))}
                </ul>
              </div>
            )}
          </>
        )}

        <div className="flex flex-wrap items-center justify-between gap-4 border-t border-slate-100 bg-slate-50/80 px-4 py-4 sm:px-6 dark:border-slate-800 dark:bg-slate-800/40">
          <div>
            <p className="text-xs font-medium uppercase tracking-wide text-slate-500 dark:text-slate-400">
              Purchased total
            </p>
            <p className="text-2xl font-bold tabular-nums">
              {formatMoney(list.totalAmount, list.currency)}
            </p>
          </div>
          {list.status === 'open' ? (
            <Button
              loading={complete.isPending}
              disabled={list.totalAmount <= 0}
              onClick={() => guard(() => complete.mutate())}
            >
              <CheckCircle2 className="size-4" /> Complete &amp; log expense
            </Button>
          ) : (
            <Button
              variant="secondary"
              loading={reopen.isPending}
              onClick={() => guard(() => reopen.mutate())}
            >
              <RotateCcw className="size-4" /> Reopen list
            </Button>
          )}
        </div>
      </Card>

      <NewShoppingListDialog open={editListOpen} list={list} onClose={() => setEditListOpen(false)} />
      <ProductDialog
        open={productDialogOpen}
        onClose={() => setProductDialogOpen(false)}
        onCreated={handleProductCreated}
      />
      <Dialog
        open={deleteDialogOpen}
        onClose={() => setDeleteDialogOpen(false)}
        title="Delete shopping list?"
        description="This removes the list and its items from your history."
      >
        <div className="space-y-4">
          {list.expenseId && (
            <label className="flex items-start gap-2.5 text-sm text-slate-700 dark:text-slate-300">
              <input
                type="checkbox"
                checked={alsoDeleteExpense}
                onChange={(e) => setAlsoDeleteExpense(e.target.checked)}
                className="mt-1 rounded border-slate-300"
              />
              <span>Also delete the linked expense ({formatMoney(list.totalAmount, list.currency)})</span>
            </label>
          )}
          <div className="flex justify-end gap-3">
            <Button variant="secondary" onClick={() => setDeleteDialogOpen(false)}>
              Cancel
            </Button>
            <Button
              loading={deleteList.isPending}
              onClick={() =>
                deleteList.mutate(
                  { id: list.id, deleteExpense: alsoDeleteExpense },
                  { onSuccess: () => navigate('/shopping') },
                )
              }
              className="bg-none bg-rose-600 shadow-rose-600/25 hover:bg-rose-700 hover:shadow-rose-600/40"
            >
              Delete list
            </Button>
          </div>
        </div>
      </Dialog>
    </div>
  )
}
