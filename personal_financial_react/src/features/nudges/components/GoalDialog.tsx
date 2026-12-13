import { zodResolver } from '@hookform/resolvers/zod'
import { Coins, Target } from 'lucide-react'
import { useForm, useWatch } from 'react-hook-form'
import { Alert } from '@/components/ui/Alert'
import { Button } from '@/components/ui/Button'
import { Dialog } from '@/components/ui/Dialog'
import { SelectField } from '@/components/ui/SelectField'
import { TextField } from '@/components/ui/TextField'
import { CURRENCIES } from '@/features/assets/categories'
import { EXPENSE_CATEGORY_META } from '@/features/expenses/categories'
import { EXPENSE_CATEGORIES, type ExpenseCategory } from '@/features/expenses/types'
import { useBaseCurrency } from '@/features/preferences/hooks'
import { cn } from '@/lib/cn'
import { useSaveNudgeGoal } from '../hooks'
import { nudgeGoalSchema, type NudgeGoalFormValues } from '../schema'
import { DEFAULT_IMPULSIVE_CATEGORIES, type NudgeGoal } from '../types'

const currencyOptions = CURRENCIES.map((code) => ({ value: code, label: code }))

interface GoalDialogProps {
  open: boolean
  onClose: () => void
  goal: NudgeGoal | null
}

export function GoalDialog({ open, onClose, goal }: GoalDialogProps) {
  return (
    <Dialog
      open={open}
      onClose={onClose}
      title={goal ? 'Edit savings goal & nudge settings' : 'Set your North Star savings goal'}
      description="Tie your preventive nudges to a concrete goal and choose which spending categories to watch."
    >
      <GoalForm goal={goal} onDone={onClose} />
    </Dialog>
  )
}

function GoalForm({ goal, onDone }: { goal: NudgeGoal | null; onDone: () => void }) {
  const baseCurrency = useBaseCurrency()
  const save = useSaveNudgeGoal()

  const {
    control,
    register,
    setValue,
    handleSubmit,
    formState: { errors },
  } = useForm<NudgeGoalFormValues>({
    resolver: zodResolver(nudgeGoalSchema),
    defaultValues: {
      goalName: goal?.goalName ?? '',
      targetAmount: goal?.targetAmount ?? 1000,
      currentAmount: goal?.currentAmount ?? 0,
      currency: goal?.currency ?? baseCurrency,
      targetCategories: goal?.targetCategories ?? DEFAULT_IMPULSIVE_CATEGORIES,
      notificationsEnabled: goal?.notificationsEnabled ?? true,
    },
  })

  const selectedCategories = useWatch({ control, name: 'targetCategories' })

  const toggleCategory = (cat: ExpenseCategory) => {
    const next = selectedCategories.includes(cat)
      ? selectedCategories.filter((c) => c !== cat)
      : [...selectedCategories, cat]
    setValue('targetCategories', next, { shouldValidate: true })
  }

  const submit = handleSubmit((values) => {
    save.mutate(values, { onSuccess: onDone })
  })

  return (
    <form onSubmit={submit} noValidate className="space-y-4">
      {save.isError && <Alert>{save.error.message}</Alert>}

      <TextField
        label="Savings goal"
        placeholder="e.g. Trip to Japan, Emergency fund"
        icon={Target}
        error={errors.goalName?.message}
        autoFocus
        {...register('goalName')}
      />

      <div className="grid grid-cols-[1fr_7rem] gap-3">
        <TextField
          label="Target amount"
          type="number"
          inputMode="decimal"
          step="0.01"
          min="0"
          placeholder="3000.00"
          icon={Coins}
          error={errors.targetAmount?.message}
          {...register('targetAmount', { valueAsNumber: true })}
        />
        <SelectField
          label="Currency"
          options={currencyOptions}
          error={errors.currency?.message}
          {...register('currency')}
        />
      </div>

      <TextField
        label="Current progress"
        type="number"
        inputMode="decimal"
        step="0.01"
        min="0"
        placeholder="0.00"
        icon={Coins}
        error={errors.currentAmount?.message}
        {...register('currentAmount', { valueAsNumber: true })}
      />

      <fieldset className="space-y-2">
        <legend className="text-sm font-medium text-slate-700 dark:text-slate-300">
          Monitored impulsive categories
        </legend>
        <p className="text-xs text-slate-500 dark:text-slate-400">
          Essential categories stay excluded unless selected here.
        </p>
        <div className="grid grid-cols-3 gap-2 sm:grid-cols-4">
          {EXPENSE_CATEGORIES.map((category) => {
            const { label, icon: Icon } = EXPENSE_CATEGORY_META[category]
            const active = selectedCategories.includes(category)
            return (
              <button
                key={category}
                type="button"
                onClick={() => toggleCategory(category)}
                aria-pressed={active}
                className={cn(
                  'flex flex-col items-center gap-1 rounded-xl border px-1.5 py-2 text-center text-xs font-medium transition-colors',
                  active
                    ? 'border-brand-500 bg-brand-50 text-brand-700 dark:border-brand-500 dark:bg-emerald-950/40 dark:text-emerald-300'
                    : 'border-slate-200 text-slate-600 hover:border-slate-300 dark:border-slate-800 dark:text-slate-300 dark:hover:border-slate-700',
                )}
              >
                <Icon className="size-4" aria-hidden />
                <span className="leading-tight">{label}</span>
              </button>
            )
          })}
        </div>
        {errors.targetCategories?.message && (
          <p className="text-xs font-medium text-rose-500">{errors.targetCategories.message}</p>
        )}
      </fieldset>

      <label className="flex cursor-pointer items-center gap-2.5 text-sm text-slate-700 dark:text-slate-300">
        <input
          type="checkbox"
          className="size-4 rounded border-slate-300 accent-brand-600"
          {...register('notificationsEnabled')}
        />
        Enable preventive weekly nudges on iOS & macOS
      </label>

      <div className="mt-6 flex justify-end gap-3">
        <Button type="button" variant="secondary" onClick={onDone}>
          Cancel
        </Button>
        <Button type="submit" loading={save.isPending}>
          {goal ? 'Save changes' : 'Save goal'}
        </Button>
      </div>
    </form>
  )
}
