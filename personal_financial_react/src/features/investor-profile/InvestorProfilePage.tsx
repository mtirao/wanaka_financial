import {
  CalendarClock,
  ChartPie,
  Coins,
  GraduationCap,
  Info,
  Leaf,
  LifeBuoy,
  PiggyBank,
  RotateCcw,
  ShieldAlert,
  ShieldCheck,
  TrendingDown,
  Waves,
} from 'lucide-react'
import { useState, type ReactNode } from 'react'
import { useSearchParams } from 'react-router-dom'
import { Button } from '@/components/ui/Button'
import { Card } from '@/components/ui/Card'
import { EmptyState, ErrorState, PageLoader } from '@/components/ui/PageStates'
import { cn } from '@/lib/cn'
import { formatMoney } from '@/lib/format'
import { AssessmentDialog } from './components/AssessmentDialog'
import { useInvestorProfile, useInvestorProfileStanding } from './hooks'
import { formatReviewDate, REVIEW_REMINDER_DAYS, type InvestorProfileStanding } from './policy'
import { ALLOCATION_CLASSES, EXPERIENCE_META, REACTION_META, RISK_TIER_META } from './meta'
import { RISK_TIERS, type InvestorProfile } from './types'

export function InvestorProfilePage() {
  const { data: profile, isPending, isError, error, refetch } = useInvestorProfile()
  const { standing } = useInvestorProfileStanding()
  const [assessing, setAssessing] = useState(false)
  const [searchParams, setSearchParams] = useSearchParams()

  // ?assess=1 (from the banner or the "complete your profile first" prompt) opens the assessment
  const dialogOpen = assessing || searchParams.has('assess')
  const closeDialog = () => {
    setAssessing(false)
    if (searchParams.has('assess'))
      setSearchParams(
        (params) => {
          params.delete('assess')
          return params
        },
        { replace: true },
      )
  }

  let content: ReactNode
  if (isPending) content = <PageLoader />
  else if (isError) content = <ErrorState message={error.message} onRetry={() => refetch()} />
  else if (profile === null)
    content = (
      <div className="space-y-6">
        <EmptyState
          icon={<ChartPie className="size-7" />}
          title="Discover your investor profile"
          description="Answer eight quick questions about your finances and your comfort with risk to get a risk profile and a suggested asset allocation. It’s required before you add assets, debts or expenses, and you’ll review it once a year."
          action={<Button onClick={() => setAssessing(true)}>Take the assessment</Button>}
        />
        <p className="flex items-start gap-1.5 text-xs text-slate-500 dark:text-slate-400">
          <Info className="mt-px size-3.5 shrink-0" aria-hidden />
          Investor profile results and suggested allocations are general informational guidance, not
          personal financial, investment, or tax advice.
        </p>
      </div>
    )
  else content = <ProfileResult profile={profile} standing={standing} onReview={() => setAssessing(true)} />

  return (
    <>
      <div className="mb-8 flex flex-wrap items-end justify-between gap-4">
        <div>
          <h1 className="text-2xl font-bold tracking-tight sm:text-3xl">Investor profile</h1>
          <p className="mt-1 text-sm text-slate-500 dark:text-slate-400">
            How much investment risk suits you, and how to split your money.
          </p>
        </div>
        {profile && (
          <Button variant="secondary" onClick={() => setAssessing(true)}>
            <RotateCcw className="size-4" /> Retake assessment
          </Button>
        )}
      </div>

      {content}

      {profile !== undefined && (
        <AssessmentDialog open={dialogOpen} onClose={closeDialog} profile={profile} />
      )}
    </>
  )
}

function ProfileResult({
  profile,
  standing,
  onReview,
}: {
  profile: InvestorProfile
  standing: InvestorProfileStanding
  onReview: () => void
}) {
  const tier = RISK_TIER_META[profile.riskTier]

  return (
    <div className="space-y-6">
      <ReviewStatus profile={profile} standing={standing} onReview={onReview} />
      <div className="grid gap-6 lg:grid-cols-[3fr_2fr]">
        <Card className="p-5 sm:p-6">
          <p className="text-sm font-medium text-slate-500 dark:text-slate-400">Your risk profile</p>
          <div className="mt-1 flex flex-wrap items-baseline gap-x-3 gap-y-1">
            <p className="text-4xl font-semibold tracking-tight">{tier.label}</p>
            <p className="text-sm text-slate-500 tabular-nums dark:text-slate-400">
              Score <span className="font-semibold text-slate-900 dark:text-white">{profile.riskScore}</span> / 100
            </p>
          </div>
          <p className="mt-2 max-w-prose text-sm text-slate-600 dark:text-slate-300">{tier.description}</p>
          <TierMeter score={profile.riskScore} />

          <div className="mt-8 space-y-4 border-t border-slate-100 pt-6 dark:border-slate-800">
            <h2 className="text-sm font-semibold">How it was scored</h2>
            <ScoreRow label="Financial capacity" hint="What you can afford" value={profile.capacityScore} />
            <ScoreRow label="Risk tolerance" hint="What you’re comfortable with" value={profile.toleranceScore} />
            <p className="text-sm text-slate-500 dark:text-slate-400">{scoringNote(profile)}</p>
          </div>
        </Card>

        <AllocationCard profile={profile} />
      </div>

      <AnswersCard profile={profile} />

      <p className="flex items-start gap-1.5 text-xs text-slate-500 dark:text-slate-400">
        <Info className="mt-px size-3.5 shrink-0" aria-hidden />
        Last assessed {new Date(profile.updatedAt).toLocaleDateString(undefined, { dateStyle: 'medium' })}.
        This is general guidance based on your answers, not personal financial advice.
      </p>
    </div>
  )
}

/** The yearly review: when it's due, and whether new information is blocked until it's done. */
function ReviewStatus({
  profile,
  standing,
  onReview,
}: {
  profile: InvestorProfile
  standing: InvestorProfileStanding
  onReview: () => void
}) {
  const due = formatReviewDate(profile.reviewDueAt)
  if (standing === 'expired')
    return (
      <div
        role="alert"
        className="flex flex-wrap items-center gap-3 rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-900 sm:flex-nowrap dark:border-amber-900/60 dark:bg-amber-950/40 dark:text-amber-200"
      >
        <ShieldAlert className="size-5 shrink-0" aria-hidden />
        <p className="min-w-0 flex-1">
          <span className="font-semibold">Your yearly review was due on {due}.</span> Until you retake the
          assessment you can still see and delete your information, but not add or change it.
        </p>
        <Button className="h-9 shrink-0" onClick={onReview}>
          Review now
        </Button>
      </div>
    )
  return (
    <p className="flex items-center gap-2 text-sm text-slate-600 dark:text-slate-300">
      {standing === 'due-soon' ? (
        <CalendarClock className="size-4 shrink-0 text-amber-600 dark:text-amber-400" aria-hidden />
      ) : (
        <ShieldCheck className="size-4 shrink-0 text-brand-600 dark:text-brand-500" aria-hidden />
      )}
      <span>
        {standing === 'due-soon'
          ? `Your yearly review is due on ${due} (within ${REVIEW_REMINDER_DAYS} days). Retake the assessment before then to keep adding information.`
          : `Up to date. Your investor profile is reviewed once a year; next review by ${due}.`}
      </span>
    </p>
  )
}

/** The score against the five tier bands: brand fill on a lighter same-ramp track. */
function TierMeter({ score }: { score: number }) {
  const current = RISK_TIERS.findLast((t) => score >= RISK_TIER_META[t].from) ?? 'conservative'
  return (
    <div className="mt-6">
      <div
        role="meter"
        aria-label="Risk score"
        aria-valuemin={0}
        aria-valuemax={100}
        aria-valuenow={score}
        aria-valuetext={`${score} of 100, ${RISK_TIER_META[current].label}`}
        className="relative h-3 overflow-hidden rounded-full bg-brand-100 dark:bg-brand-500/15"
      >
        <div
          className="h-full rounded-full bg-brand-600 dark:bg-brand-500"
          style={{ width: `${Math.max(score, score > 0 ? 2 : 0)}%` }}
        />
        {/* tier boundaries: 2px surface gaps */}
        {[20, 40, 60, 80].map((at) => (
          <span
            key={at}
            aria-hidden
            className="absolute inset-y-0 w-0.5 -translate-x-1/2 bg-white dark:bg-slate-900"
            style={{ left: `${at}%` }}
          />
        ))}
      </div>
      <ol className="mt-2 grid grid-cols-5 text-center text-xs" aria-hidden>
        {RISK_TIERS.map((t) => (
          <li
            key={t}
            className={cn(
              'truncate px-0.5',
              t === current
                ? 'font-semibold text-slate-900 dark:text-white'
                : // too narrow for five names on phones: only the current tier is named there
                  'text-slate-400 max-sm:invisible dark:text-slate-500',
            )}
          >
            {RISK_TIER_META[t].label}
          </li>
        ))}
      </ol>
    </div>
  )
}

function ScoreRow({ label, hint, value }: { label: string; hint: string; value: number }) {
  return (
    <div>
      <div className="flex items-baseline justify-between gap-3 text-sm">
        <span>
          <span className="font-medium">{label}</span>
          <span className="ml-2 hidden text-slate-400 sm:inline dark:text-slate-500">{hint}</span>
        </span>
        <span className="tabular-nums">{value}</span>
      </div>
      <div
        role="meter"
        aria-label={label}
        aria-valuemin={0}
        aria-valuemax={100}
        aria-valuenow={value}
        className="mt-2 h-2 rounded-full bg-brand-100 dark:bg-brand-500/15"
      >
        <div
          className="h-2 rounded-full bg-brand-600 dark:bg-brand-500"
          style={{ width: `${Math.max(value, value > 0 ? 2 : 0)}%` }}
        />
      </div>
    </div>
  )
}

function scoringNote(profile: InvestorProfile) {
  if (profile.capacityScore < profile.toleranceScore)
    return 'Your score is the lower of the two: your financial capacity sets the limit. A longer investment horizon or a bigger emergency fund would raise it.'
  if (profile.toleranceScore < profile.capacityScore)
    return 'Your score is the lower of the two: your comfort with risk sets it, even though your finances could handle more.'
  return 'Your score is the lower of the two; here they match.'
}

/** Ranked single-hue bars, largest first, each with its share printed. */
function AllocationCard({ profile }: { profile: InvestorProfile }) {
  const rows = ALLOCATION_CLASSES.map((c) => ({ ...c, pct: profile.targetAllocation[c.key] })).sort(
    (a, b) => b.pct - a.pct,
  )
  return (
    <Card className="p-5 sm:p-6">
      <h2 className="font-semibold">Target allocation</h2>
      <p className="mt-1 text-sm text-slate-500 dark:text-slate-400">
        A suggested split for a {RISK_TIER_META[profile.riskTier].label.toLowerCase()} investor.
      </p>
      <ul className="mt-5 space-y-5">
        {rows.map((row) => (
          <li key={row.key}>
            <div className="flex items-baseline justify-between gap-3 text-sm">
              <span className="min-w-0">
                <span className="font-medium">{row.label}</span>
                <span className="ml-2 hidden text-slate-400 sm:inline dark:text-slate-500">{row.description}</span>
              </span>
              <span className="shrink-0 font-medium tabular-nums">{row.pct}%</span>
            </div>
            <div className="mt-2 h-2 rounded-full bg-slate-100 dark:bg-slate-800">
              <div
                className="h-2 rounded-full bg-brand-600 dark:bg-brand-500"
                style={{ width: `${row.pct}%` }}
              />
            </div>
          </li>
        ))}
      </ul>
    </Card>
  )
}

function AnswersCard({ profile }: { profile: InvestorProfile }) {
  const { capacity, tolerance } = profile
  return (
    <Card className="p-5 sm:p-6">
      <h2 className="font-semibold">Your answers</h2>
      <dl className="mt-4 grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
        <Answer icon={CalendarClock} label="Investment horizon" value={plural(capacity.timeHorizonYears, 'year')} />
        <Answer icon={LifeBuoy} label="Emergency fund" value={plural(capacity.emergencyFundMonths, 'month')} />
        <Answer icon={Coins} label="Amount to invest" value={formatMoney(capacity.investableAmount, capacity.currency)} />
        <Answer
          icon={PiggyBank}
          label="Added every month"
          value={formatMoney(capacity.monthlyContribution, capacity.currency)}
        />
        <Answer icon={GraduationCap} label="Experience" value={EXPERIENCE_META[tolerance.experienceLevel].label} />
        <Answer icon={Waves} label="After a 20% drop" value={REACTION_META[tolerance.marketDropReaction].label} />
        <Answer icon={TrendingDown} label="Largest acceptable loss" value={`${tolerance.maxAcceptableLossPct}% a year`} />
        <Answer icon={Leaf} label="Sustainable (ESG)" value={tolerance.esgPreference ? 'Preferred' : 'No preference'} />
      </dl>
    </Card>
  )
}

function Answer({ icon: Icon, label, value }: { icon: typeof Coins; label: string; value: string }) {
  return (
    <div className="flex items-start gap-3">
      <div className="flex size-9 shrink-0 items-center justify-center rounded-xl bg-slate-100 text-slate-500 dark:bg-slate-800 dark:text-slate-400">
        <Icon className="size-4" aria-hidden />
      </div>
      <div className="min-w-0">
        <dt className="text-xs font-medium text-slate-500 dark:text-slate-400">{label}</dt>
        <dd className="truncate text-sm font-medium">{value}</dd>
      </div>
    </div>
  )
}

function plural(n: number, unit: string) {
  return `${n} ${unit}${n === 1 ? '' : 's'}`
}
