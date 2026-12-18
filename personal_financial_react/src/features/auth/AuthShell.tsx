import { ArrowDownRight, ArrowLeft, ArrowUpRight, PiggyBank } from 'lucide-react'
import type { ReactNode } from 'react'
import { Link } from 'react-router-dom'
import { Logo } from '@/components/Logo'

export function AuthShell({
  backTo = '/',
  backLabel = 'Back to home',
  children,
}: {
  backTo?: string
  backLabel?: string
  children: ReactNode
}) {
  return (
    <div className="grid min-h-full lg:grid-cols-2">
      <BrandPanel />

      <main className="flex items-center justify-center px-4 py-12 sm:px-8">
        <div className="w-full max-w-sm">
          <div className="mb-8 flex items-center justify-between gap-4">
            <Link
              to="/"
              className="rounded-xl focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-500 lg:hidden"
            >
              <Logo compact />
            </Link>
            <Link
              to={backTo}
              className="inline-flex items-center gap-1.5 text-xs font-medium text-slate-500 transition-colors hover:text-slate-900 dark:text-slate-400 dark:hover:text-white"
            >
              <ArrowLeft className="size-3.5" aria-hidden />
              {backLabel}
            </Link>
          </div>
          {children}
        </div>
      </main>
    </div>
  )
}

function BrandPanel() {
  return (
    <aside className="relative hidden overflow-hidden bg-slate-950 p-12 lg:flex lg:flex-col lg:justify-between">
      <div className="pointer-events-none absolute -left-32 -top-32 size-[28rem] rounded-full bg-brand-500/30 blur-3xl" />
      <div className="pointer-events-none absolute -bottom-40 -right-24 size-[30rem] rounded-full bg-sky-500/25 blur-3xl" />
      <div
        className="pointer-events-none absolute inset-0 opacity-[0.07]"
        style={{
          backgroundImage:
            'linear-gradient(#fff 1px, transparent 1px), linear-gradient(90deg, #fff 1px, transparent 1px)',
          backgroundSize: '48px 48px',
        }}
      />

      <Link
        to="/"
        className="relative w-fit rounded-xl focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-400"
      >
        <Logo light />
      </Link>

      <div className="relative mx-auto w-full max-w-md">
        <div className="animate-float rounded-2xl border border-white/10 bg-white/5 p-6 shadow-2xl backdrop-blur-xl">
          <p className="text-sm text-slate-400">Total balance</p>
          <p className="mt-1 text-3xl font-semibold tracking-tight text-white">$24,583.40</p>
          <p className="mt-1 inline-flex items-center gap-1 text-sm font-medium text-brand-400">
            <ArrowUpRight className="size-4" /> +12.4% this month
          </p>
          <Sparkline />
        </div>

        <div className="animate-float-delayed absolute -right-6 -top-10 flex items-center gap-3 rounded-xl border border-white/10 bg-white/10 px-4 py-3 shadow-xl backdrop-blur-xl">
          <div className="flex size-9 items-center justify-center rounded-lg bg-brand-500/20">
            <PiggyBank className="size-5 text-brand-400" />
          </div>
          <div>
            <p className="text-xs text-slate-400">Savings goal</p>
            <p className="text-sm font-semibold text-white">78% reached</p>
          </div>
        </div>

        <div className="animate-float-delayed absolute -bottom-10 -left-8 flex items-center gap-3 rounded-xl border border-white/10 bg-white/10 px-4 py-3 shadow-xl backdrop-blur-xl">
          <div className="flex size-9 items-center justify-center rounded-lg bg-rose-500/20">
            <ArrowDownRight className="size-5 text-rose-400" />
          </div>
          <div>
            <p className="text-xs text-slate-400">Groceries</p>
            <p className="text-sm font-semibold text-white">−$86.20</p>
          </div>
        </div>
      </div>

      <div className="relative space-y-2">
        <h2 className="text-2xl font-semibold tracking-tight text-white">
          Your finances, finally in one place.
        </h2>
        <p className="max-w-md text-sm leading-relaxed text-slate-400">
          Track spending, plan budgets and watch your savings grow — all from a single, private
          dashboard.
        </p>
      </div>
    </aside>
  )
}

function Sparkline() {
  return (
    <svg viewBox="0 0 300 80" className="mt-6 h-20 w-full" aria-hidden>
      <defs>
        <linearGradient id="spark-fill" x1="0" x2="0" y1="0" y2="1">
          <stop offset="0%" stopColor="#10b981" stopOpacity="0.4" />
          <stop offset="100%" stopColor="#10b981" stopOpacity="0" />
        </linearGradient>
      </defs>
      <path
        d="M0 62 C30 58 45 40 75 44 S120 60 150 42 S200 18 225 26 S270 14 300 8 L300 80 L0 80 Z"
        fill="url(#spark-fill)"
      />
      <path
        d="M0 62 C30 58 45 40 75 44 S120 60 150 42 S200 18 225 26 S270 14 300 8"
        fill="none"
        stroke="#34d399"
        strokeWidth="2.5"
        strokeLinecap="round"
      />
    </svg>
  )
}
