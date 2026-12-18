import { zodResolver } from '@hookform/resolvers/zod'
import { CalendarClock, Coins, Info, Leaf, LifeBuoy, PiggyBank, TrendingDown } from 'lucide-react'
import { useForm, type UseFormRegisterReturn } from 'react-hook-form'
import { Alert } from '@/components/ui/Alert'
import { Button } from '@/components/ui/Button'
import { Dialog, DialogActions } from '@/components/ui/Dialog'
import { SelectField } from '@/components/ui/SelectField'
import { TextField } from '@/components/ui/TextField'
import { CURRENCIES } from '@/features/assets/categories'
import { useBaseCurrency } from '@/features/preferences/hooks'
import { ApiError } from '@/lib/http'
import { useAssessInvestorProfile } from '../hooks'
import { EXPERIENCE_META, REACTION_META } from '../meta'
import { assessmentSchema, type AssessmentFormValues } from '../schema'
import { EXPERIENCE_LEVELS, MARKET_DROP_REACTIONS, type InvestorProfile } from '../types'

const currencyOptions = CURRENCIES.map((code) => ({ value: code, label: code }))

interface AssessmentDialogProps {
  open: boolean
  onClose: () => void
  /** The current profile: its answers pre-fill the form when retaking the assessment. */
  profile: InvestorProfile | null
}

export function AssessmentDialog({ open, onClose, profile }: AssessmentDialogProps) {
  return (
    <Dialog
      open={open}
      onClose={onClose}
      size="lg"
      title={profile ? 'Retake the assessment' : 'Investor profile assessment'}
      description="Eight quick questions about your finances and how you feel about risk."
    >
      <AssessmentForm profile={profile} onDone={onClose} />
    </Dialog>
  )
}

function AssessmentForm({ profile, onDone }: { profile: InvestorProfile | null; onDone: () => void }) {
  const baseCurrency = useBaseCurrency()
  const assess = useAssessInvestorProfile()
  const {
    register,
    handleSubmit,
    formState: { errors },
  } = useForm<AssessmentFormValues>({
    resolver: zodResolver(assessmentSchema),
    defaultValues: profile
      ? { capacity: profile.capacity, tolerance: profile.tolerance }
      : {
          capacity: { currency: baseCurrency, monthlyContribution: 0 },
          tolerance: { esgPreference: false },
        },
  })

  const onSubmit = handleSubmit((values) => assess.mutate(values, { onSuccess: onDone }))
  const capacityErrors = errors.capacity
  const toleranceErrors = errors.tolerance

  return (
    <form onSubmit={onSubmit} noValidate className="space-y-6">
      {assess.isError && <Alert>{errorMessage(assess.error)}</Alert>}

      <section className="space-y-4">
        <SectionTitle step={1} title="Your finances" />
        <div className="grid gap-4 sm:grid-cols-2">
          <TextField
            label="Investment horizon (years)"
            type="number"
            inputMode="numeric"
            min="1"
            max="60"
            placeholder="e.g. 15"
            icon={CalendarClock}
            error={capacityErrors?.timeHorizonYears?.message}
            {...register('capacity.timeHorizonYears', { valueAsNumber: true })}
          />
          <TextField
            label="Emergency fund (months)"
            type="number"
            inputMode="numeric"
            min="0"
            max="120"
            placeholder="Months of expenses saved"
            icon={LifeBuoy}
            error={capacityErrors?.emergencyFundMonths?.message}
            {...register('capacity.emergencyFundMonths', { valueAsNumber: true })}
          />
        </div>
        <div className="grid gap-4 sm:grid-cols-[1fr_1fr_7rem]">
          <TextField
            label="Amount to invest"
            type="number"
            inputMode="decimal"
            step="0.01"
            min="0"
            placeholder="0.00"
            icon={Coins}
            error={capacityErrors?.investableAmount?.message}
            {...register('capacity.investableAmount', { valueAsNumber: true })}
          />
          <TextField
            label="Added every month"
            type="number"
            inputMode="decimal"
            step="0.01"
            min="0"
            placeholder="0.00"
            icon={PiggyBank}
            error={capacityErrors?.monthlyContribution?.message}
            {...register('capacity.monthlyContribution', { valueAsNumber: true })}
          />
          <SelectField
            label="Currency"
            options={currencyOptions}
            error={capacityErrors?.currency?.message}
            {...register('capacity.currency')}
          />
        </div>
      </section>

      <section className="space-y-4">
        <SectionTitle step={2} title="Your attitude to risk" />
        <ChoiceGroup
          legend="Investing experience"
          columns="sm:grid-cols-3"
          options={EXPERIENCE_LEVELS.map((value) => ({ value, ...EXPERIENCE_META[value] }))}
          field={register('tolerance.experienceLevel')}
          error={toleranceErrors?.experienceLevel?.message}
        />
        <ChoiceGroup
          legend="If your investments dropped 20% in a month, you would…"
          columns="grid-cols-2"
          options={MARKET_DROP_REACTIONS.map((value) => ({ value, ...REACTION_META[value] }))}
          field={register('tolerance.marketDropReaction')}
          error={toleranceErrors?.marketDropReaction?.message}
        />
        <TextField
          label="Largest yearly loss you could accept (%)"
          type="number"
          inputMode="numeric"
          min="0"
          max="100"
          placeholder="e.g. 20"
          icon={TrendingDown}
          error={toleranceErrors?.maxAcceptableLossPct?.message}
          {...register('tolerance.maxAcceptableLossPct', { valueAsNumber: true })}
        />
        <label className="flex cursor-pointer items-start gap-3 rounded-xl border border-slate-200 p-3.5 text-sm transition-colors hover:border-slate-300 dark:border-slate-800 dark:hover:border-slate-700">
          <input
            type="checkbox"
            className="mt-0.5 size-4 rounded accent-brand-600"
            {...register('tolerance.esgPreference')}
          />
          <span>
            <span className="flex items-center gap-1.5 font-medium">
              <Leaf className="size-4 text-brand-600 dark:text-brand-400" aria-hidden />
              Prefer sustainable (ESG) investments
            </span>
            <span className="text-slate-500 dark:text-slate-400">
              Environmental, social and governance criteria.
            </span>
          </span>
        </label>
      </section>

      <p className="flex items-start gap-1.5 text-xs text-slate-500 dark:text-slate-400">
        <Info className="mt-px size-3.5 shrink-0" aria-hidden />
        This assessment generates general informational guidance based on your answers and does not
        constitute personal financial, investment, or tax advice.
      </p>

      <DialogActions>
        <Button type="button" variant="secondary" onClick={onDone}>
          Cancel
        </Button>
        <Button type="submit" loading={assess.isPending}>
          {profile ? 'Update my profile' : 'See my profile'}
        </Button>
      </DialogActions>
    </form>
  )
}

function SectionTitle({ step, title }: { step: number; title: string }) {
  return (
    <h3 className="flex items-center gap-2 text-sm font-semibold">
      <span className="flex size-6 items-center justify-center rounded-full bg-brand-50 text-xs text-brand-700 dark:bg-brand-500/15 dark:text-brand-400">
        {step}
      </span>
      {title}
    </h3>
  )
}

/** Radio group as tappable cards (one tap, the choices stay visible). */
function ChoiceGroup({
  legend,
  options,
  columns,
  field,
  error,
}: {
  legend: string
  options: ReadonlyArray<{ value: string; label: string; description: string }>
  columns: string
  field: UseFormRegisterReturn
  error?: string
}) {
  return (
    <fieldset className="space-y-1.5">
      <legend className="mb-1.5 text-sm font-medium text-slate-700 dark:text-slate-300">{legend}</legend>
      <div className={`grid gap-2 ${columns}`}>
        {options.map((option) => (
          <label key={option.value} className="relative">
            <input type="radio" value={option.value} className="peer sr-only" {...field} />
            <span className="flex h-full cursor-pointer flex-col gap-0.5 rounded-xl border border-slate-200 px-3 py-2.5 text-sm transition-colors hover:border-slate-300 peer-checked:border-brand-500 peer-checked:bg-brand-50 peer-focus-visible:ring-4 peer-focus-visible:ring-brand-500/20 dark:border-slate-800 dark:hover:border-slate-700 dark:peer-checked:border-brand-500 dark:peer-checked:bg-emerald-950/40">
              <span className="font-medium">{option.label}</span>
              <span className="text-xs text-slate-500 dark:text-slate-400">{option.description}</span>
            </span>
          </label>
        ))}
      </div>
      {error && <p className="text-xs font-medium text-rose-500">{error}</p>}
    </fieldset>
  )
}

function errorMessage(error: Error) {
  if (error instanceof ApiError && (error.status === undefined || error.status >= 500))
    return 'The assessment couldn’t be saved right now. Please try again in a moment.'
  return error.message
}
