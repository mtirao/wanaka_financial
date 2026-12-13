import { zodResolver } from '@hookform/resolvers/zod'
import { CalendarDays, NotebookPen, Plus } from 'lucide-react'
import { useState } from 'react'
import { useForm } from 'react-hook-form'
import { Alert } from '@/components/ui/Alert'
import { Button } from '@/components/ui/Button'
import { Dialog } from '@/components/ui/Dialog'
import { SelectField } from '@/components/ui/SelectField'
import { TextField } from '@/components/ui/TextField'
import { CURRENCIES } from '@/features/assets/categories'
import { emptyToNull } from '@/features/assets/schema'
import { EXPENSE_CATEGORY_META } from '@/features/expenses/categories'
import { EXPENSE_CATEGORIES } from '@/features/expenses/types'
import { useBaseCurrency } from '@/features/preferences/hooks'
import { todayIso } from '@/lib/format'
import { useCreateShoppingList, useStores, useUpdateShoppingList } from '../hooks'
import { shoppingListSchema, type ShoppingListFormValues } from '../schema'
import type { ShoppingListDetail } from '../types'
import { StoreDialog } from './StoreDialog'

const currencyOptions = CURRENCIES.map((c) => ({ value: c, label: c }))
const categoryOptions = EXPENSE_CATEGORIES.map((c) => ({ value: c, label: EXPENSE_CATEGORY_META[c].label }))

interface NewShoppingListDialogProps {
  open: boolean
  onClose: () => void
  list?: ShoppingListDetail
  onCreated?: (list: ShoppingListDetail) => void
}

export function NewShoppingListDialog({ open, onClose, list, onCreated }: NewShoppingListDialogProps) {
  return (
    <Dialog
      open={open}
      onClose={onClose}
      title={list ? 'Edit shopping list' : 'New shopping list'}
      description={
        list
          ? 'Change the store, date, currency, or expense category.'
          : 'Pick the store for this trip. Completing the list logs the total as an expense.'
      }
    >
      <ShoppingListForm key={list?.id ?? 'new'} list={list} onDone={onClose} onCreated={onCreated} />
    </Dialog>
  )
}

function ShoppingListForm({
  list,
  onDone,
  onCreated,
}: {
  list?: ShoppingListDetail
  onDone: () => void
  onCreated?: (list: ShoppingListDetail) => void
}) {
  const baseCurrency = useBaseCurrency()
  const stores = useStores()
  const create = useCreateShoppingList()
  const update = useUpdateShoppingList(list?.id ?? '')
  const [storeDialogOpen, setStoreDialogOpen] = useState(false)

  const {
    register,
    handleSubmit,
    setValue,
    formState: { errors },
  } = useForm<ShoppingListFormValues>({
    resolver: zodResolver(shoppingListSchema),
    defaultValues: {
      storeId: list?.store.id ?? stores.data?.[0]?.id ?? '',
      title: list?.title ?? '',
      shoppingDate: list?.shoppingDate ?? todayIso(),
      currency: list?.currency ?? baseCurrency,
      category: list?.category ?? 'groceries',
      notes: list?.notes ?? '',
    },
  })

  const mutation = list ? update : create
  const storeOptions = [
    { value: '', label: stores.data?.length ? 'Choose a store…' : 'No stores yet — add one below' },
    ...(stores.data ?? []).map((s) => ({
      value: s.id,
      label: s.address ? `${s.name} (${s.address})` : s.name,
    })),
  ]

  const submit = handleSubmit((values) => {
    const payload = {
      storeId: values.storeId,
      title: emptyToNull(values.title ?? ''),
      shoppingDate: values.shoppingDate,
      currency: values.currency,
      category: values.category,
      notes: emptyToNull(values.notes ?? ''),
    }
    if (list) {
      update.mutate(payload, { onSuccess: onDone })
    } else {
      create.mutate(payload, {
        onSuccess: (created) => {
          onCreated?.(created)
          onDone()
        },
      })
    }
  })

  return (
    <>
      <form onSubmit={submit} noValidate className="space-y-4">
        {mutation.isError && <Alert>{mutation.error.message}</Alert>}
        <div className="space-y-1.5">
          <div className="flex items-end gap-2">
            <div className="min-w-0 flex-1">
              <SelectField
                label="Store"
                options={storeOptions}
                error={errors.storeId?.message}
                {...register('storeId')}
              />
            </div>
            <Button
              type="button"
              variant="secondary"
              className="h-10 shrink-0 px-3"
              onClick={() => setStoreDialogOpen(true)}
            >
              <Plus className="size-4" /> Store
            </Button>
          </div>
        </div>
        <TextField
          label="Title (optional)"
          placeholder="e.g. Weekly groceries, Sunday BBQ"
          icon={NotebookPen}
          error={errors.title?.message}
          {...register('title')}
        />
        <div className="grid grid-cols-2 gap-3">
          <TextField
            label="Date"
            type="date"
            icon={CalendarDays}
            error={errors.shoppingDate?.message}
            {...register('shoppingDate')}
          />
          <SelectField
            label="Currency"
            options={currencyOptions}
            error={errors.currency?.message}
            {...register('currency')}
          />
        </div>
        <SelectField
          label="Expense category"
          options={categoryOptions}
          error={errors.category?.message}
          {...register('category')}
        />
        <TextField
          label="Notes (optional)"
          placeholder="Optional trip notes"
          error={errors.notes?.message}
          {...register('notes')}
        />
        <div className="mt-6 flex justify-end gap-3">
          <Button type="button" variant="secondary" onClick={onDone}>
            Cancel
          </Button>
          <Button type="submit" loading={mutation.isPending}>
            {list ? 'Save changes' : 'Create list'}
          </Button>
        </div>
      </form>

      <StoreDialog
        open={storeDialogOpen}
        onClose={() => setStoreDialogOpen(false)}
        onCreated={(created) => setValue('storeId', created.id, { shouldValidate: true })}
      />
    </>
  )
}
