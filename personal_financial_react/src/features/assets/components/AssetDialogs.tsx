import { zodResolver } from '@hookform/resolvers/zod'
import { CalendarDays, Coins, Hash, NotebookPen, Tag } from 'lucide-react'
import { useForm, useWatch, type UseFormRegisterReturn } from 'react-hook-form'
import { Alert } from '@/components/ui/Alert'
import { Button } from '@/components/ui/Button'
import { Dialog, DialogActions } from '@/components/ui/Dialog'
import { SelectField } from '@/components/ui/SelectField'
import { TextField } from '@/components/ui/TextField'
import { useBaseCurrency } from '@/features/preferences/hooks'
import { todayIso } from '@/lib/format'
import { CATEGORIES_BY_KIND, CATEGORY_META, CURRENCIES, KIND_TEXT } from '../categories'
import { useAddValuation, useCreateAsset, useUpdateAsset } from '../hooks'
import {
  createAssetSchema,
  emptyToNull,
  hasQuantity,
  quantityToApi,
  updateAssetSchema,
  valuationSchema,
  type CreateAssetFormValues,
  type UpdateAssetFormValues,
  type ValuationFormValues,
} from '../schema'
import type { Asset, AssetKind } from '../types'

const categoryOptions = (kind: AssetKind) =>
  CATEGORIES_BY_KIND[kind].map((value) => ({ value, label: CATEGORY_META[value].label }))
const currencyOptions = CURRENCIES.map((code) => ({ value: code, label: code }))
const capitalize = (text: string) => text[0].toUpperCase() + text.slice(1)

interface DialogProps {
  open: boolean
  onClose: () => void
}

/* ------------------------------------------------------------------ create */

export function CreateAssetDialog({ open, onClose, kind }: DialogProps & { kind: AssetKind }) {
  const text = KIND_TEXT[kind]
  return (
    <Dialog
      open={open}
      onClose={onClose}
      title={`Add ${kind === 'asset' ? 'an' : 'a'} ${text.singular}`}
      description={text.createDescription}
    >
      <CreateAssetForm kind={kind} onDone={onClose} />
    </Dialog>
  )
}

function CreateAssetForm({ kind, onDone }: { kind: AssetKind; onDone: () => void }) {
  const text = KIND_TEXT[kind]
  const create = useCreateAsset()
  const baseCurrency = useBaseCurrency()
  const {
    control,
    register,
    handleSubmit,
    formState: { errors },
  } = useForm<CreateAssetFormValues>({
    resolver: zodResolver(createAssetSchema),
    defaultValues: {
      kind,
      name: '',
      category: CATEGORIES_BY_KIND[kind][0],
      currency: baseCurrency,
      notes: '',
      quantity: '',
      valuedAt: todayIso(),
    },
  })

  const selectedCategory = useWatch({ control, name: 'category' })
  const isEquity = kind === 'asset' && selectedCategory === 'equity'

  const onSubmit = handleSubmit((values) =>
    create.mutate(
      {
        ...values,
        notes: emptyToNull(values.notes),
        quantity: quantityToApi(values.quantity, values.category),
      },
      { onSuccess: onDone },
    ),
  )

  return (
    <form onSubmit={onSubmit} noValidate className="space-y-4">
      {create.isError && <Alert>{create.error.message}</Alert>}
      <TextField
        label={isEquity ? 'Ticker / name' : 'Name'}
        placeholder={isEquity ? 'e.g. AAPL, BBVA.MC, YPFD.BA' : text.namePlaceholder}
        icon={Tag}
        error={errors.name?.message}
        autoFocus
        {...register('name')}
      />
      <div className="grid grid-cols-[1fr_7rem] gap-3">
        <SelectField
          label="Category"
          options={categoryOptions(kind)}
          error={errors.category?.message}
          {...register('category')}
        />
        <SelectField
          label="Currency"
          options={currencyOptions}
          error={errors.currency?.message}
          {...register('currency')}
        />
      </div>
      {isEquity && (
        <TextField
          label="Shares held (optional)"
          type="number"
          inputMode="decimal"
          step="any"
          min="0"
          placeholder="e.g. 10 or 2.5"
          icon={Hash}
          error={errors.quantity?.message}
          {...register('quantity')}
        />
      )}
      <ValueAndDateFields
        valueField={register('value', { valueAsNumber: true })}
        dateField={register('valuedAt')}
        valueError={errors.value?.message}
        dateError={errors.valuedAt?.message}
        valueLabel={`Current ${text.valueNoun}`}
        dateLabel={`${capitalize(text.valueNoun)} as of`}
      />
      <TextField
        label="Notes (optional)"
        placeholder={text.notesPlaceholder}
        icon={NotebookPen}
        error={errors.notes?.message}
        {...register('notes')}
      />
      <DialogActions>
        <Button type="button" variant="secondary" onClick={onDone}>
          Cancel
        </Button>
        <Button type="submit" loading={create.isPending}>
          Add {text.singular}
        </Button>
      </DialogActions>
    </form>
  )
}

/* -------------------------------------------------------------------- edit */

export function EditAssetDialog({ open, onClose, asset }: DialogProps & { asset: Asset }) {
  return (
    <Dialog open={open} onClose={onClose} title={`Edit ${KIND_TEXT[asset.kind].singular}`}>
      <EditAssetForm asset={asset} onDone={onClose} />
    </Dialog>
  )
}

function EditAssetForm({ asset, onDone }: { asset: Asset; onDone: () => void }) {
  const update = useUpdateAsset(asset.id)
  const {
    control,
    register,
    handleSubmit,
    formState: { errors },
  } = useForm<UpdateAssetFormValues>({
    resolver: zodResolver(updateAssetSchema),
    defaultValues: {
      name: asset.name,
      category: asset.category,
      notes: asset.notes ?? '',
      quantity: hasQuantity(asset.quantity) ? String(asset.quantity) : '',
    },
  })

  const selectedCategory = useWatch({ control, name: 'category' })
  const isEquity = asset.kind === 'asset' && selectedCategory === 'equity'

  const onSubmit = handleSubmit((values) =>
    update.mutate(
      {
        ...values,
        notes: emptyToNull(values.notes),
        quantity: quantityToApi(values.quantity, values.category),
      },
      { onSuccess: onDone },
    ),
  )

  return (
    <form onSubmit={onSubmit} noValidate className="space-y-4">
      {update.isError && <Alert>{update.error.message}</Alert>}
      <TextField
        label={isEquity ? 'Ticker / name' : 'Name'}
        icon={Tag}
        error={errors.name?.message}
        {...register('name')}
      />
      <SelectField
        label="Category"
        options={categoryOptions(asset.kind)}
        error={errors.category?.message}
        {...register('category')}
      />
      {isEquity && (
        <TextField
          label="Shares held (optional)"
          type="number"
          inputMode="decimal"
          step="any"
          min="0"
          placeholder="e.g. 10 or 2.5"
          icon={Hash}
          error={errors.quantity?.message}
          {...register('quantity')}
        />
      )}
      <TextField
        label="Notes (optional)"
        icon={NotebookPen}
        error={errors.notes?.message}
        {...register('notes')}
      />
      <p className="text-xs text-slate-500 dark:text-slate-400">
        Currency ({asset.currency}) can’t be changed because the history is recorded in it.
      </p>
      <DialogActions>
        <Button type="button" variant="secondary" onClick={onDone}>
          Cancel
        </Button>
        <Button type="submit" loading={update.isPending}>
          Save changes
        </Button>
      </DialogActions>
    </form>
  )
}

/* --------------------------------------------------------------- valuation */

export function AddValuationDialog({ open, onClose, asset }: DialogProps & { asset: Asset }) {
  const noun = KIND_TEXT[asset.kind].valueNoun
  return (
    <Dialog
      open={open}
      onClose={onClose}
      title={`Update ${noun}`}
      description={`Record the ${noun} of ${asset.name} on a given date. Earlier entries stay in the history.`}
    >
      <AddValuationForm asset={asset} onDone={onClose} />
    </Dialog>
  )
}

function AddValuationForm({ asset, onDone }: { asset: Asset; onDone: () => void }) {
  const noun = KIND_TEXT[asset.kind].valueNoun
  const addValuation = useAddValuation(asset.id)
  const {
    register,
    handleSubmit,
    formState: { errors },
  } = useForm<ValuationFormValues>({
    resolver: zodResolver(valuationSchema),
    defaultValues: { valuedAt: todayIso(), note: '' },
  })

  const onSubmit = handleSubmit((values) =>
    addValuation.mutate({ ...values, note: emptyToNull(values.note) }, { onSuccess: onDone }),
  )

  return (
    <form onSubmit={onSubmit} noValidate className="space-y-4">
      {addValuation.isError && <Alert>{addValuation.error.message}</Alert>}
      <ValueAndDateFields
        valueField={register('value', { valueAsNumber: true })}
        dateField={register('valuedAt')}
        valueError={errors.value?.message}
        dateError={errors.valuedAt?.message}
        valueLabel={
          asset.category === 'equity' && hasQuantity(asset.quantity)
            ? `New price per share (${asset.currency})`
            : `New ${noun} (${asset.currency})`
        }
        dateLabel={`${capitalize(noun)} as of`}
        autoFocus
      />
      <TextField
        label="Note (optional)"
        placeholder={asset.kind === 'asset' ? 'e.g. Appraisal, monthly statement' : 'e.g. Monthly payment, statement'}
        icon={NotebookPen}
        error={errors.note?.message}
        {...register('note')}
      />
      <DialogActions>
        <Button type="button" variant="secondary" onClick={onDone}>
          Cancel
        </Button>
        <Button type="submit" loading={addValuation.isPending}>
          Save {noun}
        </Button>
      </DialogActions>
    </form>
  )
}

/* ------------------------------------------------------------------ shared */

function ValueAndDateFields({
  valueField,
  dateField,
  valueError,
  dateError,
  valueLabel,
  dateLabel,
  autoFocus,
}: {
  valueField: UseFormRegisterReturn
  dateField: UseFormRegisterReturn
  valueError?: string
  dateError?: string
  valueLabel: string
  dateLabel: string
  autoFocus?: boolean
}) {
  return (
    <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
      <TextField
        label={valueLabel}
        type="number"
        inputMode="decimal"
        step="0.01"
        min="0"
        placeholder="0.00"
        icon={Coins}
        error={valueError}
        autoFocus={autoFocus}
        {...valueField}
      />
      <TextField
        label={dateLabel}
        type="date"
        max={todayIso()}
        icon={CalendarDays}
        error={dateError}
        {...dateField}
      />
    </div>
  )
}
