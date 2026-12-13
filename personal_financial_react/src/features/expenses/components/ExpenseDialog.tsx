import { zodResolver } from '@hookform/resolvers/zod'
import { CalendarDays, Clock, Coins, NotebookPen, Trash } from 'lucide-react'
import { useState, type ReactNode } from 'react'
import { useForm, type UseFormRegisterReturn } from 'react-hook-form'
import { Alert } from '@/components/ui/Alert'
import { Button } from '@/components/ui/Button'
import { Dialog } from '@/components/ui/Dialog'
import { SelectField } from '@/components/ui/SelectField'
import { TextField } from '@/components/ui/TextField'
import { CURRENCIES } from '@/features/assets/categories'
import { emptyToNull } from '@/features/assets/schema'
import { useBaseCurrency } from '@/features/preferences/hooks'
import { todayIso } from '@/lib/format'
import { EXPENSE_CATEGORY_META } from '../categories'
import { useCreateExpense, useDeleteExpense, useUpdateExpense } from '../hooks'
import { expenseSchema, type ExpenseFormValues } from '../schema'
import { EXPENSE_CATEGORIES, type Expense, type ExpenseInput } from '../types'

const currencyOptions = CURRENCIES.map((code) => ({ value: code, label: code }))

function nowTimeHm(): string {
  const now = new Date()
  return `${String(now.getHours()).padStart(2, '0')}:${String(now.getMinutes()).padStart(2, '0')}`
}

interface ExpenseDialogProps {
  open: boolean
  onClose: () => void
  /** Edit this expense; omit to add a new one. */
  expense?: Expense
  /** Pre-filled date for a new expense (defaults to today). */
  defaultDate?: string
}

export function ExpenseDialog({ open, onClose, expense, defaultDate }: ExpenseDialogProps) {
  return (
    <Dialog
      open={open}
      onClose={onClose}
      title={expense ? 'Edit expense' : 'Add an expense'}
      description={expense ? undefined : 'What did you spend money on?'}
    >
      {expense ? (
        <EditExpenseForm expense={expense} onDone={onClose} />
      ) : (
        <CreateExpenseForm defaultDate={defaultDate} onDone={onClose} />
      )}
    </Dialog>
  )
}

function CreateExpenseForm({ defaultDate, onDone }: { defaultDate?: string; onDone: () => void }) {
  const create = useCreateExpense()
  const baseCurrency = useBaseCurrency()
  const isPastDefault = Boolean(defaultDate && defaultDate < todayIso())
  return (
    <ExpenseForm
      defaultValues={{
        currency: baseCurrency,
        category: 'groceries',
        date: isPastDefault && defaultDate ? defaultDate : todayIso(),
        spentTime: isPastDefault ? '' : nowTimeHm(),
        description: '',
      }}
      submitLabel="Add expense"
      mutation={create}
      onSubmit={(input) => create.mutate(input, { onSuccess: onDone })}
      onCancel={onDone}
    />
  )
}

function EditExpenseForm({ expense, onDone }: { expense: Expense; onDone: () => void }) {
  const update = useUpdateExpense(expense.id)
  const remove = useDeleteExpense(expense.id)
  const [confirming, setConfirming] = useState(false)

  return (
    <ExpenseForm
      defaultValues={{
        amount: expense.amount,
        currency: expense.currency,
        category: expense.category,
        date: expense.date,
        spentTime: expense.spentTime ?? '',
        description: expense.description ?? '',
      }}
      submitLabel="Save changes"
      mutation={update}
      extraError={remove.isError ? remove.error.message : undefined}
      onSubmit={(input) => update.mutate(input, { onSuccess: onDone })}
      onCancel={onDone}
      leftAction={
        confirming ? (
          <Button
            type="button"
            loading={remove.isPending}
            onClick={() => remove.mutate(undefined, { onSuccess: onDone })}
            className="bg-none bg-rose-600 shadow-rose-600/25 hover:bg-rose-700 hover:shadow-rose-600/40"
          >
            Confirm delete
          </Button>
        ) : (
          <Button
            type="button"
            variant="ghost"
            className="px-3 text-rose-600 hover:text-rose-700 dark:text-rose-400"
            onClick={() => setConfirming(true)}
          >
            <Trash className="size-4" /> Delete
          </Button>
        )
      }
    />
  )
}

function ExpenseForm({
  defaultValues,
  submitLabel,
  mutation,
  extraError,
  onSubmit,
  onCancel,
  leftAction,
}: {
  defaultValues: Partial<ExpenseFormValues>
  submitLabel: string
  mutation: { isPending: boolean; isError: boolean; error: Error | null }
  extraError?: string
  onSubmit: (input: ExpenseInput) => void
  onCancel: () => void
  leftAction?: ReactNode
}) {
  const {
    register,
    handleSubmit,
    formState: { errors },
  } = useForm<ExpenseFormValues>({ resolver: zodResolver(expenseSchema), defaultValues })

  const submit = handleSubmit((values) =>
    onSubmit({
      ...values,
      spentTime: emptyToNull(values.spentTime),
      description: emptyToNull(values.description),
    }),
  )
  const error = mutation.isError ? mutation.error?.message : extraError

  return (
    <form onSubmit={submit} noValidate className="space-y-4">
      {error && <Alert>{error}</Alert>}
      <div className="grid grid-cols-[1fr_7rem] gap-3">
        <TextField
          label="Amount"
          type="number"
          inputMode="decimal"
          step="0.01"
          min="0"
          placeholder="0.00"
          icon={Coins}
          error={errors.amount?.message}
          autoFocus
          {...register('amount', { valueAsNumber: true })}
        />
        <SelectField
          label="Currency"
          options={currencyOptions}
          error={errors.currency?.message}
          {...register('currency')}
        />
      </div>
      <CategoryPicker field={register('category')} error={errors.category?.message} />
      <div className="grid grid-cols-[1fr_9rem] gap-3">
        <TextField
          label="Date"
          type="date"
          max={todayIso()}
          icon={CalendarDays}
          error={errors.date?.message}
          {...register('date')}
        />
        <TextField
          label="Time (optional)"
          type="time"
          icon={Clock}
          error={errors.spentTime?.message}
          {...register('spentTime')}
        />
      </div>
      <TextField
        label="Description (optional)"
        placeholder="e.g. Weekly groceries, Uber to work"
        icon={NotebookPen}
        error={errors.description?.message}
        {...register('description')}
      />
      <div className="mt-6 flex items-center gap-3">
        {leftAction}
        <div className="ml-auto flex gap-3">
          <Button type="button" variant="secondary" onClick={onCancel}>
            Cancel
          </Button>
          <Button type="submit" loading={mutation.isPending}>
            {submitLabel}
          </Button>
        </div>
      </div>
    </form>
  )
}

/** Category as a grid of icon chips (radio group): one tap instead of opening a select. */
function CategoryPicker({ field, error }: { field: UseFormRegisterReturn; error?: string }) {
  return (
    <fieldset className="space-y-1.5">
      <legend className="mb-1.5 text-sm font-medium text-slate-700 dark:text-slate-300">
        Category
      </legend>
      <div className="grid grid-cols-3 gap-2 sm:grid-cols-4">
        {EXPENSE_CATEGORIES.map((category) => {
          const { label, icon: Icon } = EXPENSE_CATEGORY_META[category]
          return (
            <label key={category} className="relative">
              <input type="radio" value={category} className="peer sr-only" {...field} />
              <span className="flex h-full cursor-pointer flex-col items-center gap-1 rounded-xl border border-slate-200 px-1 py-2.5 text-center text-xs font-medium text-slate-600 transition-colors hover:border-slate-300 peer-checked:border-brand-500 peer-checked:bg-brand-50 peer-checked:text-brand-700 peer-focus-visible:ring-4 peer-focus-visible:ring-brand-500/20 dark:border-slate-800 dark:text-slate-300 dark:hover:border-slate-700 dark:peer-checked:border-brand-500 dark:peer-checked:bg-emerald-950/40 dark:peer-checked:text-emerald-300">
                <Icon className="size-5" aria-hidden />
                <span className="leading-tight">{label}</span>
              </span>
            </label>
          )
        })}
      </div>
      {error && <p className="text-xs font-medium text-rose-500">{error}</p>}
    </fieldset>
  )
}
