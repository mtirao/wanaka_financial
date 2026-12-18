import { ArrowUpRight, BellRing, ChartPie, PiggyBank, TrendingUp } from 'lucide-react'

const ALLOCATION_SEGMENTS = [
  { label: 'Equities', pct: 55, color: 'bg-brand-400' },
  { label: 'Fixed Income', pct: 25, color: 'bg-sky-400' },
  { label: 'Alternatives', pct: 10, color: 'bg-indigo-400' },
  { label: 'Cash', pct: 10, color: 'bg-slate-400' },
]

/**
 * Interactive-style preview of the Wanaka dashboard rendered with crisp HTML + SVG
 * so it adapts smoothly across screen sizes and never relies on static screenshots.
 */
export function HeroDashboardPreview() {
  return (
    <div className="relative mx-auto w-full max-w-lg lg:max-w-none">
      {/* Ambient glow behind the preview card */}
      <div
        aria-hidden
        className="pointer-events-none absolute -inset-4 rounded-3xl bg-gradient-to-tr from-brand-500/20 via-sky-500/15 to-transparent blur-2xl"
      />

      {/* Main dark glass preview shell */}
      <div className="relative overflow-hidden rounded-3xl border border-slate-800/80 bg-slate-950 p-6 text-white shadow-2xl shadow-slate-950/30 sm:p-7">
        {/* Subtle grid texture matching LoginPage */}
        <div
          aria-hidden
          className="pointer-events-none absolute inset-0 opacity-[0.06]"
          style={{
            backgroundImage:
              'linear-gradient(#fff 1px, transparent 1px), linear-gradient(90deg, #fff 1px, transparent 1px)',
            backgroundSize: '36px 36px',
          }}
        />

        {/* Window chrome + currency pill */}
        <div className="relative flex items-center justify-between gap-3 border-b border-white/10 pb-4">
          <div className="flex items-center gap-2">
            <span className="size-2.5 rounded-full bg-rose-400/80" aria-hidden />
            <span className="size-2.5 rounded-full bg-amber-400/80" aria-hidden />
            <span className="size-2.5 rounded-full bg-brand-400/80" aria-hidden />
            <span className="ml-2 text-xs font-medium text-slate-400">Net Worth Overview</span>
          </div>
          <div className="flex items-center gap-1.5 rounded-full border border-white/10 bg-white/5 px-2.5 py-1 text-xs font-medium text-slate-300">
            <span>USD</span>
            <span className="text-slate-500">·</span>
            <span className="text-brand-400">1Y</span>
          </div>
        </div>

        {/* Net worth hero figure */}
        <div className="relative mt-5 flex flex-wrap items-end justify-between gap-4">
          <div>
            <p className="text-xs font-medium uppercase tracking-wider text-slate-400">
              Total Net Worth
            </p>
            <p className="mt-1 text-3xl font-bold tracking-tight text-white sm:text-4xl">
              $142,860.40
            </p>
          </div>
          <span className="inline-flex items-center gap-1 rounded-full bg-brand-500/15 px-3 py-1 text-xs font-semibold text-brand-400 ring-1 ring-inset ring-brand-400/30">
            <ArrowUpRight className="size-3.5" aria-hidden />
            +11.4% this year
          </span>
        </div>

        {/* Net worth area chart SVG */}
        <div className="relative mt-5 rounded-2xl border border-white/10 bg-white/[0.03] p-4">
          <div className="mb-2 flex items-center justify-between text-[11px] text-slate-400">
            <span>Jan</span>
            <span>Apr</span>
            <span>Jul</span>
            <span>Oct</span>
            <span className="font-medium text-slate-200">Now</span>
          </div>
          <svg viewBox="0 0 360 100" className="h-24 w-full" aria-hidden>
            <defs>
              <linearGradient id="home-networth-fill" x1="0" x2="0" y1="0" y2="1">
                <stop offset="0%" stopColor="#10b981" stopOpacity="0.38" />
                <stop offset="100%" stopColor="#10b981" stopOpacity="0" />
              </linearGradient>
            </defs>
            {/* Subtle horizontal guide lines */}
            <line x1="0" y1="25" x2="360" y2="25" stroke="rgba(255,255,255,0.06)" strokeWidth="1" />
            <line x1="0" y1="55" x2="360" y2="55" stroke="rgba(255,255,255,0.06)" strokeWidth="1" />
            <line x1="0" y1="85" x2="360" y2="85" stroke="rgba(255,255,255,0.06)" strokeWidth="1" />
            <path
              d="M0 80 C36 74 58 62 92 65 S145 72 182 50 S238 30 278 36 S324 18 360 12 L360 100 L0 100 Z"
              fill="url(#home-networth-fill)"
            />
            <path
              d="M0 80 C36 74 58 62 92 65 S145 72 182 50 S238 30 278 36 S324 18 360 12"
              fill="none"
              stroke="#34d399"
              strokeWidth="2.5"
              strokeLinecap="round"
            />
            <circle cx="360" cy="12" r="4" fill="#34d399" stroke="#020617" strokeWidth="2" />
          </svg>
        </div>

        {/* 3-column summary metrics */}
        <div className="relative mt-4 grid grid-cols-3 gap-2.5 sm:gap-3">
          <div className="rounded-xl border border-white/10 bg-white/[0.04] p-3">
            <p className="text-[11px] text-slate-400">Assets</p>
            <p className="mt-0.5 text-sm font-semibold text-white sm:text-base">$174,200</p>
            <p className="mt-0.5 text-[11px] text-brand-400">6 holdings</p>
          </div>
          <div className="rounded-xl border border-white/10 bg-white/[0.04] p-3">
            <p className="text-[11px] text-slate-400">Debts</p>
            <p className="mt-0.5 text-sm font-semibold text-white sm:text-base">$29,100</p>
            <p className="mt-0.5 text-[11px] text-sky-400">−4.2% QoQ</p>
          </div>
          <div className="rounded-xl border border-white/10 bg-white/[0.04] p-3">
            <p className="text-[11px] text-slate-400">Month spend</p>
            <p className="mt-0.5 text-sm font-semibold text-white sm:text-base">$2,240</p>
            <p className="mt-0.5 text-[11px] text-brand-400">−8% vs last mo</p>
          </div>
        </div>

        {/* Bottom mini-panels: Behavioral Nudge + Investor Profile */}
        <div className="relative mt-4 grid gap-3 sm:grid-cols-2">
          <div className="flex items-start gap-3 rounded-xl border border-white/10 bg-white/[0.05] p-3.5">
            <div className="flex size-9 shrink-0 items-center justify-center rounded-lg bg-brand-500/20 text-brand-400">
              <PiggyBank className="size-4" aria-hidden />
            </div>
            <div className="min-w-0">
              <div className="flex items-center gap-1.5">
                <BellRing className="size-3 text-brand-400" aria-hidden />
                <p className="text-[11px] font-medium text-slate-400">Savings Nudge</p>
              </div>
              <p className="mt-0.5 truncate text-xs font-semibold text-white">
                $340 rescued this month
              </p>
              <p className="mt-0.5 text-[11px] text-slate-400">78% to Emergency Fund</p>
            </div>
          </div>

          <div className="flex items-start gap-3 rounded-xl border border-white/10 bg-white/[0.05] p-3.5">
            <div className="flex size-9 shrink-0 items-center justify-center rounded-lg bg-sky-500/20 text-sky-400">
              <ChartPie className="size-4" aria-hidden />
            </div>
            <div className="min-w-0 flex-1">
              <p className="text-[11px] font-medium text-slate-400">Investor Profile</p>
              <p className="mt-0.5 truncate text-xs font-semibold text-white">
                Balanced · Score 64
              </p>
              <div className="mt-2 flex h-1.5 w-full overflow-hidden rounded-full bg-white/10">
                {ALLOCATION_SEGMENTS.map((seg) => (
                  <div
                    key={seg.label}
                    className={seg.color}
                    style={{ width: `${seg.pct}%` }}
                    title={`${seg.label}: ${seg.pct}%`}
                  />
                ))}
              </div>
            </div>
          </div>
        </div>
      </div>

      {/* Subtle floating badge on larger viewports */}
      <div className="animate-float pointer-events-none absolute -right-4 -top-5 hidden items-center gap-2.5 rounded-xl border border-slate-200 bg-white px-3.5 py-2.5 shadow-xl dark:border-slate-800 dark:bg-slate-900 sm:flex">
        <div className="flex size-8 items-center justify-center rounded-lg bg-brand-500/15 text-brand-600 dark:text-brand-400">
          <TrendingUp className="size-4" aria-hidden />
        </div>
        <div>
          <p className="text-[11px] text-slate-500 dark:text-slate-400">Multi-currency</p>
          <p className="text-xs font-semibold text-slate-900 dark:text-white">USD · EUR · GBP +</p>
        </div>
      </div>
    </div>
  )
}
