import { BellRing, ChartPie, CreditCard, LayoutDashboard, LogOut, Receipt, ShoppingCart, Wallet } from 'lucide-react'
import { Link, NavLink, Outlet, useNavigate } from 'react-router-dom'
import { Logo } from '@/components/Logo'
import { Button } from '@/components/ui/Button'
import { useCurrentUser, useLogout } from '@/features/auth/useAuth'
import {
  InvestorProfileBanner,
  InvestorProfileGateProvider,
} from '@/features/investor-profile/components/InvestorProfileGate'
import { displayName, initialsOf, useProfile } from '@/features/profile/hooks'
import { cn } from '@/lib/cn'

const NAV = [
  { to: '/overview', label: 'Overview', icon: LayoutDashboard },
  { to: '/assets', label: 'Assets', icon: Wallet },
  { to: '/debts', label: 'Debts', icon: CreditCard },
  { to: '/expenses', label: 'Expenses', icon: Receipt },
  { to: '/shopping', label: 'Shopping', icon: ShoppingCart },
  { to: '/nudges', label: 'Nudges', icon: BellRing },
  { to: '/investor-profile', label: 'Investing', icon: ChartPie },
]

/**
 * Shell for authenticated pages: top bar with navigation and the user menu. Pages render inside
 * the investor-profile gate (banner + `useRequireInvestorProfile` for add / edit actions).
 */
export function AppLayout() {
  const { data: user } = useCurrentUser()
  const logout = useLogout()
  const navigate = useNavigate()
  const { data: profile } = useProfile()
  const name = displayName(profile, user?.name ?? '')

  return (
    <div className="min-h-full bg-slate-50 dark:bg-slate-950">
      <header className="sticky top-0 z-20 border-b border-slate-200 bg-white/80 backdrop-blur-lg dark:border-slate-800 dark:bg-slate-900/80">
        <div className="mx-auto flex h-16 max-w-6xl items-center gap-3 px-4 sm:gap-6 sm:px-6">
          <Link
            to="/overview"
            className="rounded-xl focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-500"
          >
            <Logo compact className="[&>span]:hidden lg:[&>span]:inline" />
          </Link>
          <nav className="flex gap-1" aria-label="Main">
            {NAV.map(({ to, label, icon: Icon }) => (
              <NavLink
                key={to}
                to={to}
                end={to === '/overview'}
                className={({ isActive }) =>
                  cn(
                    'flex items-center gap-2 rounded-lg px-3 py-2 text-sm font-medium transition-colors',
                    isActive
                      ? 'bg-slate-100 text-slate-900 dark:bg-slate-800 dark:text-white'
                      : 'text-slate-500 hover:text-slate-900 dark:text-slate-400 dark:hover:text-white',
                  )
                }
              >
                <Icon className="size-4" aria-hidden />
                <span className="sr-only sm:not-sr-only">{label}</span>
              </NavLink>
            ))}
          </nav>
          <div className="ml-auto flex items-center gap-2">
            <NavLink
              to="/profile"
              title={name}
              aria-label="Your profile"
              className={({ isActive }) =>
                cn(
                  'flex items-center gap-2.5 rounded-full p-0.5 pr-0.5 transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-500 md:pr-3',
                  isActive ? 'bg-slate-100 dark:bg-slate-800' : 'hover:bg-slate-100 dark:hover:bg-slate-800',
                )
              }
            >
              <span className="flex size-9 items-center justify-center rounded-full bg-gradient-to-br from-brand-500 to-sky-500 text-xs font-semibold text-white">
                {initialsOf(name)}
              </span>
              <span className="hidden max-w-36 truncate text-sm font-medium md:inline">{name}</span>
            </NavLink>
            <Button
              variant="ghost"
              className="px-3"
              loading={logout.isPending}
              onClick={() => logout.mutate(undefined, { onSettled: () => navigate('/') })}
              aria-label="Sign out"
            >
              {!logout.isPending && <LogOut className="size-4" />}
              <span className="hidden sm:inline">Sign out</span>
            </Button>
          </div>
        </div>
      </header>
      <main className="mx-auto max-w-6xl px-4 py-8 sm:px-6 sm:py-10">
        <InvestorProfileGateProvider>
          <InvestorProfileBanner />
          <Outlet />
        </InvestorProfileGateProvider>
      </main>
    </div>
  )
}
