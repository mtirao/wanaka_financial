import {
  ArrowRight,
  BellRing,
  ChartPie,
  CheckCircle2,
  Globe,
  Laptop,
  LayoutDashboard,
  Lock,
  Receipt,
  ShieldCheck,
  ShoppingCart,
  Smartphone,
  Sparkles,
  Wallet,
} from 'lucide-react'
import { Link } from 'react-router-dom'
import { Logo } from '@/components/Logo'
import { useCurrentUser } from '@/features/auth/useAuth'
import { cn } from '@/lib/cn'
import { HeroDashboardPreview } from './components/HeroDashboardPreview'

const CURRENT_YEAR = new Date().getFullYear()

const NAV_LINKS = [
  { href: '#features', label: 'Features' },
  { href: '#how-it-works', label: 'How it works' },
  { href: '#security', label: 'Security' },
  { href: '#platforms', label: 'Platforms' },
]

const PILLARS = [
  {
    title: 'One true net worth number',
    description:
      'Combine assets, liabilities, and expenses across currencies into a single, dated timeline you can trust.',
  },
  {
    title: 'Spend smarter every week',
    description:
      'Compare store unit prices, monitor month-over-month pace, and catch impulse spending windows early.',
  },
  {
    title: 'Invest with annual discipline',
    description:
      'Anchor every decision to your real financial capacity and risk tolerance with structured yearly check-ins.',
  },
]

const FEATURES = [
  {
    icon: LayoutDashboard,
    accent: 'bg-brand-500/10 text-brand-600 dark:text-brand-400',
    title: 'Net Worth & Multi-Currency Overview',
    description:
      'See your complete balance sheet at a glance. Convert holdings and spending into your preferred base currency with 3M, 1Y, and All-time history charts.',
  },
  {
    icon: Wallet,
    accent: 'bg-sky-500/10 text-sky-600 dark:text-sky-400',
    title: 'Assets & Debts with Valuation History',
    description:
      'Track cash, bank accounts, stocks, crypto, retirement, real estate, mortgages, and loans. Keep an append-only valuation history to see every change over time.',
  },
  {
    icon: Receipt,
    accent: 'bg-amber-500/10 text-amber-600 dark:text-amber-400',
    title: 'Daily Expenses & Pace Comparisons',
    description:
      'Log spending across 12 intuitive categories with per-day bar charts and automatic comparisons against the same days of the previous month.',
  },
  {
    icon: ShoppingCart,
    accent: 'bg-violet-500/10 text-violet-600 dark:text-violet-400',
    title: 'Smart Shopping & Unit Price Memory',
    description:
      'Organize store-linked shopping lists, reuse products, compare normalized prices per unit or weight (kg, g, lb, oz), and turn completed trips into expenses.',
  },
  {
    icon: BellRing,
    accent: 'bg-rose-500/10 text-rose-600 dark:text-rose-400',
    title: 'Behavioral Nudges & Savings Goals',
    description:
      'Define a North Star savings goal, uncover high-vulnerability spending times from your own history, and track how much cash you rescue along the way.',
  },
  {
    icon: ChartPie,
    accent: 'bg-teal-500/10 text-teal-600 dark:text-teal-400',
    title: 'Investor Profile & Yearly Review',
    description:
      'Evaluate financial capacity alongside risk tolerance to get a clear risk tier and target asset allocation — refreshed yearly to stay aligned with your life.',
  },
]

const STEPS = [
  {
    step: '01',
    title: 'Establish your Investor Profile',
    description:
      'Complete a quick assessment of your time horizon, emergency cushion, and risk tolerance to set your baseline risk tier and target allocation.',
  },
  {
    step: '02',
    title: 'Record holdings & daily spending',
    description:
      'Add your assets, debts, dated valuations, expenses, and shopping lists in their native currencies — Wanaka converts totals into your base currency.',
  },
  {
    step: '03',
    title: 'Track progress & act on insights',
    description:
      'Watch your net worth trend over time, spot rising categories early, and use behavioral nudges to channel rescued cash toward your savings goal.',
  },
]

const SECURITY_POINTS = [
  {
    title: 'Zero bank password scraping',
    description:
      'You stay in full control. Wanaka never asks for your banking credentials or connects to third-party data brokers.',
  },
  {
    title: 'Strict per-user isolation',
    description:
      'Every asset, valuation, expense, and shopping list is strictly scoped to your private account — no ads, no resale of financial data.',
  },
  {
    title: 'Hardened session authentication',
    description:
      'Passwords are protected with bcrypt and sessions use HttpOnly, SameSite=Lax cookies with no auth tokens exposed to browser scripts.',
  },
]

const PLATFORMS = [
  {
    icon: Globe,
    name: 'Web App',
    detail: 'Full desktop & mobile browser dashboard with fast charts and dark mode.',
  },
  {
    icon: Laptop,
    name: 'iPhone, iPad & Mac',
    detail: 'Native SwiftUI multiplatform app with offline support and instant sync.',
  },
  {
    icon: Smartphone,
    name: 'Android',
    detail: 'Native Jetpack Compose app designed for phones and tablets.',
  },
]

const primaryButtonClasses = cn(
  'inline-flex h-11 items-center justify-center gap-2 rounded-xl px-5 text-sm font-semibold transition-all duration-200',
  'bg-gradient-to-r from-brand-500 to-sky-500 text-white shadow-lg shadow-brand-500/25',
  'hover:shadow-brand-500/40 hover:brightness-110',
  'focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-500 focus-visible:ring-offset-2 dark:focus-visible:ring-offset-slate-950',
)

const secondaryButtonClasses = cn(
  'inline-flex h-11 items-center justify-center gap-2 rounded-xl px-5 text-sm font-semibold transition-all duration-200',
  'border border-slate-200 bg-white text-slate-700 hover:bg-slate-50',
  'dark:border-slate-800 dark:bg-slate-900 dark:text-slate-200 dark:hover:bg-slate-800',
  'focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-500 focus-visible:ring-offset-2 dark:focus-visible:ring-offset-slate-950',
)

export function HomePage() {
  const { data: user } = useCurrentUser()
  const isSignedIn = Boolean(user)
  const ctaTo = isSignedIn ? '/overview' : '/login'
  const ctaLabel = isSignedIn ? 'Go to Dashboard' : 'Sign in'

  return (
    <div className="min-h-full bg-white text-slate-900 dark:bg-slate-950 dark:text-slate-100">
      {/* Top Navigation */}
      <header className="sticky top-0 z-30 border-b border-slate-200/80 bg-white/80 backdrop-blur-lg dark:border-slate-800/80 dark:bg-slate-950/80">
        <div className="mx-auto flex h-16 max-w-6xl items-center justify-between gap-4 px-4 sm:px-6">
          <Link
            to="/"
            className="rounded-xl focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-500"
          >
            <Logo className="[&>span]:text-base sm:[&>span]:text-lg" />
          </Link>

          <nav className="hidden items-center gap-1 md:flex" aria-label="Homepage sections">
            {NAV_LINKS.map((item) => (
              <a
                key={item.href}
                href={item.href}
                className="rounded-lg px-3 py-2 text-sm font-medium text-slate-600 transition-colors hover:bg-slate-100 hover:text-slate-900 dark:text-slate-300 dark:hover:bg-slate-900 dark:hover:text-white"
              >
                {item.label}
              </a>
            ))}
          </nav>

          <div className="flex items-center gap-2">
            <Link to={ctaTo} className={cn(primaryButtonClasses, 'h-9 px-4 text-xs sm:h-10 sm:text-sm')}>
              <span>{ctaLabel}</span>
              <ArrowRight className="size-4" aria-hidden />
            </Link>
          </div>
        </div>
      </header>

      <main>
        {/* Hero Section */}
        <section className="relative overflow-hidden border-b border-slate-100 dark:border-slate-900">
          {/* Ambient radial glows */}
          <div
            aria-hidden
            className="pointer-events-none absolute -left-40 -top-40 size-[32rem] rounded-full bg-brand-500/15 blur-3xl dark:bg-brand-500/20"
          />
          <div
            aria-hidden
            className="pointer-events-none absolute -right-40 top-10 size-[30rem] rounded-full bg-sky-500/15 blur-3xl dark:bg-sky-500/15"
          />

          <div className="relative mx-auto grid max-w-6xl items-center gap-12 px-4 py-16 sm:px-6 sm:py-24 lg:grid-cols-12 lg:gap-10">
            <div className="lg:col-span-6">
              <div className="inline-flex items-center gap-2 rounded-full border border-brand-500/25 bg-brand-50 px-3.5 py-1 text-xs font-semibold text-brand-700 dark:border-brand-400/20 dark:bg-brand-500/10 dark:text-brand-400">
                <Sparkles className="size-3.5" aria-hidden />
                <span>Private Personal Finance · Multi-Currency</span>
              </div>

              <h1 className="mt-6 text-4xl font-bold tracking-tight text-slate-900 sm:text-5xl lg:leading-[1.1] dark:text-white">
                See your entire financial picture,{' '}
                <span className="bg-gradient-to-r from-brand-600 to-sky-500 bg-clip-text text-transparent dark:from-brand-400 dark:to-sky-400">
                  clearly and privately.
                </span>
              </h1>

              <p className="mt-5 max-w-xl text-base leading-relaxed text-slate-600 sm:text-lg dark:text-slate-300">
                Wanaka Personal Financial brings your net worth, assets, debts, daily expenses,
                shopping prices, and investor risk profile together in one calm, ad-free workspace.
              </p>

              <div className="mt-8 flex flex-wrap items-center gap-3">
                <Link to={ctaTo} className={primaryButtonClasses}>
                  <span>{isSignedIn ? 'Open your dashboard' : 'Sign in to your account'}</span>
                  <ArrowRight className="size-4" aria-hidden />
                </Link>
                <a href="#how-it-works" className={secondaryButtonClasses}>
                  See how it works
                </a>
              </div>

              <div className="mt-8 flex flex-wrap items-center gap-x-6 gap-y-2 text-xs font-medium text-slate-500 dark:text-slate-400">
                <span className="inline-flex items-center gap-1.5">
                  <ShieldCheck className="size-4 text-brand-600 dark:text-brand-400" aria-hidden />
                  No ads or data selling
                </span>
                <span className="inline-flex items-center gap-1.5">
                  <Lock className="size-4 text-brand-600 dark:text-brand-400" aria-hidden />
                  HttpOnly session security
                </span>
                <span className="inline-flex items-center gap-1.5">
                  <Globe className="size-4 text-brand-600 dark:text-brand-400" aria-hidden />
                  Web, Apple &amp; Android
                </span>
              </div>
            </div>

            <div className="lg:col-span-6">
              <HeroDashboardPreview />
            </div>
          </div>
        </section>

        {/* Core Pillars Strip */}
        <section className="border-b border-slate-100 bg-slate-50/70 py-12 dark:border-slate-900 dark:bg-slate-900/40">
          <div className="mx-auto grid max-w-6xl gap-8 px-4 sm:px-6 md:grid-cols-3">
            {PILLARS.map((pillar) => (
              <div key={pillar.title} className="space-y-1.5">
                <h2 className="text-base font-semibold text-slate-900 dark:text-white">
                  {pillar.title}
                </h2>
                <p className="text-sm leading-relaxed text-slate-600 dark:text-slate-400">
                  {pillar.description}
                </p>
              </div>
            ))}
          </div>
        </section>

        {/* Features Grid */}
        <section id="features" className="scroll-mt-20 py-20 sm:py-24">
          <div className="mx-auto max-w-6xl px-4 sm:px-6">
            <div className="max-w-2xl">
              <p className="text-sm font-semibold text-brand-600 dark:text-brand-400">
                Built for real life
              </p>
              <h2 className="mt-2 text-3xl font-bold tracking-tight text-slate-900 sm:text-4xl dark:text-white">
                Everything you need to understand and grow your finances
              </h2>
              <p className="mt-3 text-base text-slate-600 dark:text-slate-400">
                From daily grocery runs to long-term portfolio allocation, every tool works together
                inside one unified model.
              </p>
            </div>

            <div className="mt-12 grid gap-6 sm:grid-cols-2 lg:grid-cols-3">
              {FEATURES.map(({ icon: Icon, accent, title, description }) => (
                <article
                  key={title}
                  className="group rounded-2xl border border-slate-200 bg-white p-6 shadow-sm transition-all duration-200 hover:-translate-y-0.5 hover:border-brand-500/40 hover:shadow-md dark:border-slate-800 dark:bg-slate-900 dark:hover:border-brand-500/40"
                >
                  <div
                    className={cn(
                      'flex size-11 items-center justify-center rounded-xl',
                      accent,
                    )}
                  >
                    <Icon className="size-5" aria-hidden />
                  </div>
                  <h3 className="mt-5 text-lg font-semibold tracking-tight text-slate-900 dark:text-white">
                    {title}
                  </h3>
                  <p className="mt-2 text-sm leading-relaxed text-slate-600 dark:text-slate-400">
                    {description}
                  </p>
                </article>
              ))}
            </div>
          </div>
        </section>

        {/* How It Works */}
        <section
          id="how-it-works"
          className="scroll-mt-20 border-y border-slate-100 bg-slate-50/70 py-20 sm:py-24 dark:border-slate-900 dark:bg-slate-900/40"
        >
          <div className="mx-auto max-w-6xl px-4 sm:px-6">
            <div className="mx-auto max-w-2xl text-center">
              <p className="text-sm font-semibold text-brand-600 dark:text-brand-400">
                How it works
              </p>
              <h2 className="mt-2 text-3xl font-bold tracking-tight text-slate-900 sm:text-4xl dark:text-white">
                A simple rhythm that keeps you on track
              </h2>
              <p className="mt-3 text-base text-slate-600 dark:text-slate-400">
                Start with a clear financial baseline, update balances and expenses in seconds, and
                let trends and nudges guide smarter habits.
              </p>
            </div>

            <div className="mt-14 grid gap-6 md:grid-cols-3">
              {STEPS.map((item) => (
                <div
                  key={item.step}
                  className="relative rounded-2xl border border-slate-200 bg-white p-6 shadow-sm dark:border-slate-800 dark:bg-slate-900"
                >
                  <span className="inline-flex size-10 items-center justify-center rounded-xl bg-gradient-to-br from-brand-500 to-sky-500 text-sm font-bold text-white shadow-md shadow-brand-500/20">
                    {item.step}
                  </span>
                  <h3 className="mt-5 text-lg font-semibold text-slate-900 dark:text-white">
                    {item.title}
                  </h3>
                  <p className="mt-2 text-sm leading-relaxed text-slate-600 dark:text-slate-400">
                    {item.description}
                  </p>
                </div>
              ))}
            </div>
          </div>
        </section>

        {/* Privacy/Security + Platforms */}
        <section id="security" className="scroll-mt-20 py-20 sm:py-24">
          <div className="mx-auto grid max-w-6xl gap-8 px-4 sm:px-6 lg:grid-cols-12">
            {/* Security Card */}
            <div className="rounded-3xl border border-slate-200 bg-white p-8 shadow-sm lg:col-span-7 dark:border-slate-800 dark:bg-slate-900">
              <div className="inline-flex items-center gap-2 rounded-full bg-brand-50 px-3 py-1 text-xs font-semibold text-brand-700 dark:bg-brand-500/10 dark:text-brand-400">
                <ShieldCheck className="size-3.5" aria-hidden />
                <span>Privacy &amp; Security</span>
              </div>
              <h2 className="mt-4 text-2xl font-bold tracking-tight text-slate-900 sm:text-3xl dark:text-white">
                Your financial life belongs only to you
              </h2>
              <p className="mt-3 text-sm leading-relaxed text-slate-600 sm:text-base dark:text-slate-400">
                Wanaka is designed as a private personal finance service — never an ad network or
                credit-card lead generator.
              </p>

              <ul className="mt-7 space-y-4">
                {SECURITY_POINTS.map((point) => (
                  <li key={point.title} className="flex items-start gap-3">
                    <CheckCircle2
                      className="mt-0.5 size-5 shrink-0 text-brand-600 dark:text-brand-400"
                      aria-hidden
                    />
                    <div>
                      <p className="text-sm font-semibold text-slate-900 dark:text-white">
                        {point.title}
                      </p>
                      <p className="mt-0.5 text-sm text-slate-600 dark:text-slate-400">
                        {point.description}
                      </p>
                    </div>
                  </li>
                ))}
              </ul>
            </div>

            {/* Cross-Platform Card */}
            <div
              id="platforms"
              className="scroll-mt-24 flex flex-col justify-between rounded-3xl border border-slate-200 bg-slate-50/80 p-8 shadow-sm lg:col-span-5 dark:border-slate-800 dark:bg-slate-900/70"
            >
              <div>
                <p className="text-sm font-semibold text-sky-600 dark:text-sky-400">
                  Everywhere you are
                </p>
                <h2 className="mt-2 text-2xl font-bold tracking-tight text-slate-900 dark:text-white">
                  One account across every screen
                </h2>
                <p className="mt-3 text-sm leading-relaxed text-slate-600 dark:text-slate-400">
                  Check your net worth on the web at your desk or log an expense on the go from our
                  native companion apps.
                </p>

                <div className="mt-6 space-y-4">
                  {PLATFORMS.map(({ icon: Icon, name, detail }) => (
                    <div
                      key={name}
                      className="flex items-start gap-3.5 rounded-2xl border border-slate-200/80 bg-white p-4 dark:border-slate-800 dark:bg-slate-950/60"
                    >
                      <div className="flex size-10 shrink-0 items-center justify-center rounded-xl bg-sky-500/10 text-sky-600 dark:text-sky-400">
                        <Icon className="size-5" aria-hidden />
                      </div>
                      <div>
                        <p className="text-sm font-semibold text-slate-900 dark:text-white">
                          {name}
                        </p>
                        <p className="mt-0.5 text-xs leading-relaxed text-slate-600 dark:text-slate-400">
                          {detail}
                        </p>
                      </div>
                    </div>
                  ))}
                </div>
              </div>
            </div>
          </div>
        </section>

        {/* Bottom CTA Banner */}
        <section className="pb-20 sm:pb-24">
          <div className="mx-auto max-w-6xl px-4 sm:px-6">
            <div className="relative overflow-hidden rounded-3xl bg-slate-950 px-6 py-12 text-center shadow-2xl sm:px-12 sm:py-16">
              <div
                aria-hidden
                className="pointer-events-none absolute -left-24 -top-24 size-80 rounded-full bg-brand-500/30 blur-3xl"
              />
              <div
                aria-hidden
                className="pointer-events-none absolute -bottom-24 -right-24 size-80 rounded-full bg-sky-500/25 blur-3xl"
              />

              <div className="relative mx-auto max-w-2xl">
                <h2 className="text-3xl font-bold tracking-tight text-white sm:text-4xl">
                  Ready to check in on your finances?
                </h2>
                <p className="mt-3 text-sm leading-relaxed text-slate-300 sm:text-base">
                  Sign in to review your net worth, log today&apos;s expenses, or check your
                  savings nudges.
                </p>
                <div className="mt-8 flex flex-wrap items-center justify-center gap-3">
                  <Link to={ctaTo} className={primaryButtonClasses}>
                    <span>{isSignedIn ? 'Go to Dashboard' : 'Sign in to Wanaka'}</span>
                    <ArrowRight className="size-4" aria-hidden />
                  </Link>
                </div>
                {!isSignedIn && (
                  <p className="mt-4 text-xs text-slate-400">
                    Private access — sign in with your existing Wanaka account.
                  </p>
                )}
              </div>
            </div>
          </div>
        </section>
      </main>

      {/* Footer */}
      <footer className="border-t border-slate-200 bg-slate-50/70 py-10 dark:border-slate-800 dark:bg-slate-950">
        <div className="mx-auto flex max-w-6xl flex-col gap-6 px-4 sm:px-6 md:flex-row md:items-center md:justify-between">
          <div className="space-y-1.5">
            <Logo className="[&>span]:text-base" />
            <p className="text-xs text-slate-500 dark:text-slate-400">
              Informational personal finance tracking — not financial advice.
            </p>
          </div>

          <div className="flex flex-wrap items-center gap-x-6 gap-y-2 text-sm text-slate-600 dark:text-slate-400">
            {NAV_LINKS.map((item) => (
              <a
                key={item.href}
                href={item.href}
                className="transition-colors hover:text-slate-900 dark:hover:text-white"
              >
                {item.label}
              </a>
            ))}
            <Link
              to="/privacy"
              className="transition-colors hover:text-slate-900 dark:hover:text-white"
            >
              Privacy
            </Link>
            <Link
              to="/terms"
              className="transition-colors hover:text-slate-900 dark:hover:text-white"
            >
              Terms
            </Link>
            <Link
              to={ctaTo}
              className="font-semibold text-brand-600 transition-colors hover:text-brand-700 dark:text-brand-400 dark:hover:text-brand-300"
            >
              {ctaLabel}
            </Link>
          </div>
        </div>
        <div className="mx-auto mt-8 max-w-6xl border-t border-slate-200/70 px-4 pt-6 text-xs text-slate-500 sm:px-6 dark:border-slate-800/70 dark:text-slate-500">
          © {CURRENT_YEAR} Wanaka Personal Financial. All rights reserved.
        </div>
      </footer>
    </div>
  )
}
