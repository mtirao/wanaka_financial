import { useQueryClient } from '@tanstack/react-query'
import { CalendarClock, ChartPie, ShieldAlert } from 'lucide-react'
import { useCallback, useState, type ReactNode } from 'react'
import { Link, useLocation, useNavigate } from 'react-router-dom'
import { Button } from '@/components/ui/Button'
import { Dialog, DialogActions } from '@/components/ui/Dialog'
import { cn } from '@/lib/cn'
import { ASSESS_PATH, InvestorProfileGateContext } from '../gate'
import { investorProfileQuery, useInvestorProfileStanding } from '../hooks'
import { formatReviewDate, standingOf } from '../policy'

/**
 * Blocks "add / edit" actions until the investor profile is complete and less than a year old.
 * The backend enforces the same rule (403); this only explains it before the user fills a form.
 */
export function InvestorProfileGateProvider({ children }: { children: ReactNode }) {
  const { profile } = useInvestorProfileStanding()
  const [blocked, setBlocked] = useState<'missing' | 'expired' | null>(null)
  const navigate = useNavigate()
  const queryClient = useQueryClient()

  const guard = useCallback(
    (action: () => void) => {
      // waits for the profile if it's still loading; if it can't be loaded the action goes
      // ahead and the server has the last word
      queryClient
        .ensureQueryData(investorProfileQuery)
        .then((loaded) => {
          const now = standingOf(loaded)
          if (now === 'missing' || now === 'expired') setBlocked(now)
          else action()
        })
        .catch(action)
    },
    [queryClient],
  )

  const close = () => setBlocked(null)

  return (
    <InvestorProfileGateContext value={guard}>
      {children}
      <Dialog
        open={blocked !== null}
        onClose={close}
        title={blocked === 'expired' ? 'Time to review your investor profile' : 'Complete your investor profile first'}
      >
        <p className="text-sm text-slate-600 dark:text-slate-300">
          {blocked === 'expired' && profile
            ? `Your last assessment was on ${formatReviewDate(profile.updatedAt)}, more than a year ago. Your investor profile is reviewed once a year: retake the assessment to keep adding information.`
            : 'Your investor profile comes first: answer eight quick questions about your finances and your comfort with risk before adding assets, debts or expenses.'}
        </p>
        <DialogActions>
          <Button variant="secondary" onClick={close}>
            Not now
          </Button>
          <Button
            onClick={() => {
              close()
              navigate(ASSESS_PATH)
            }}
          >
            {blocked === 'expired' ? 'Review it now' : 'Take the assessment'}
          </Button>
        </DialogActions>
      </Dialog>
    </InvestorProfileGateContext>
  )
}

/** Banner above every page (except the investor profile itself) while the profile needs attention. */
export function InvestorProfileBanner() {
  const { standing, profile } = useInvestorProfileStanding()
  const { pathname } = useLocation()
  if (pathname.startsWith('/investor-profile')) return null
  if (standing !== 'missing' && standing !== 'expired' && standing !== 'due-soon') return null

  const urgent = standing !== 'due-soon'
  const Icon = standing === 'missing' ? ChartPie : standing === 'expired' ? ShieldAlert : CalendarClock
  const message =
    standing === 'missing'
      ? 'Complete your investor profile to start adding your assets, debts and expenses.'
      : standing === 'expired'
        ? `Your investor profile’s yearly review was due on ${formatReviewDate(profile!.reviewDueAt)}. Review it to keep adding information.`
        : `Your investor profile’s yearly review is due on ${formatReviewDate(profile!.reviewDueAt)}.`

  return (
    <div
      role={urgent ? 'alert' : 'status'}
      className={cn(
        'mb-8 flex flex-wrap items-center gap-3 rounded-xl border p-3.5 text-sm sm:flex-nowrap',
        urgent
          ? 'border-amber-200 bg-amber-50 text-amber-900 dark:border-amber-900/60 dark:bg-amber-950/40 dark:text-amber-200'
          : 'border-slate-200 bg-white text-slate-700 dark:border-slate-800 dark:bg-slate-900 dark:text-slate-300',
      )}
    >
      <Icon className="size-4 shrink-0" aria-hidden />
      <span className="min-w-0 flex-1">{message}</span>
      <Link
        to={ASSESS_PATH}
        className={cn(
          'shrink-0 rounded-lg px-3 py-1.5 font-semibold transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-500',
          urgent
            ? 'bg-amber-900/10 hover:bg-amber-900/15 dark:bg-amber-200/10 dark:hover:bg-amber-200/15'
            : 'text-brand-700 hover:bg-slate-100 dark:text-brand-400 dark:hover:bg-slate-800',
        )}
      >
        {standing === 'missing' ? 'Take the assessment' : 'Review now'}
      </Link>
    </div>
  )
}
