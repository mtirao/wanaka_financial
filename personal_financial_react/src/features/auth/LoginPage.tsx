import { zodResolver } from '@hookform/resolvers/zod'
import {
  ArrowDownRight,
  ArrowLeft,
  ArrowUpRight,
  Eye,
  EyeOff,
  Lock,
  Mail,
  PiggyBank,
  ShieldCheck,
} from 'lucide-react'
import { useState } from 'react'
import { useForm } from 'react-hook-form'
import { Link, useLocation, useNavigate, type Location } from 'react-router-dom'
import { Logo } from '@/components/Logo'
import { Alert } from '@/components/ui/Alert'
import { Button } from '@/components/ui/Button'
import { TextField } from '@/components/ui/TextField'
import { loginSchema, type LoginFormValues } from './schema'
import { useLogin } from './useAuth'

export function LoginPage() {
  const navigate = useNavigate()
  const location = useLocation()
  const rawFrom = (location.state as { from?: Location } | null)?.from?.pathname
  const from = rawFrom && rawFrom !== '/' && rawFrom !== '/login' ? rawFrom : '/overview'

  const [showPassword, setShowPassword] = useState(false)
  const login = useLogin()

  const {
    register,
    handleSubmit,
    formState: { errors },
  } = useForm<LoginFormValues>({
    resolver: zodResolver(loginSchema),
    defaultValues: { username: '', password: '', rememberMe: false },
  })

  const onSubmit = handleSubmit((values) => {
    login.mutate(values, { onSuccess: () => navigate(from, { replace: true }) })
  })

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
              to="/"
              className="inline-flex items-center gap-1.5 text-xs font-medium text-slate-500 transition-colors hover:text-slate-900 dark:text-slate-400 dark:hover:text-white"
            >
              <ArrowLeft className="size-3.5" aria-hidden />
              Back to home
            </Link>
          </div>

          <div className="mb-8 space-y-2">
            <h1 className="text-3xl font-bold tracking-tight">Welcome back</h1>
            <p className="text-sm text-slate-500 dark:text-slate-400">
              Sign in to keep track of your money.
            </p>
          </div>

          {login.isError && <Alert className="mb-6">{login.error.message}</Alert>}

          <form onSubmit={onSubmit} noValidate className="space-y-5">
            <TextField
              label="Email or username"
              type="text"
              autoComplete="username"
              autoCapitalize="none"
              spellCheck={false}
              placeholder="you@example.com"
              icon={Mail}
              error={errors.username?.message}
              autoFocus
              {...register('username')}
            />

            <TextField
              label="Password"
              type={showPassword ? 'text' : 'password'}
              autoComplete="current-password"
              placeholder="••••••••"
              icon={Lock}
              error={errors.password?.message}
              labelAside={
                <a
                  href="#"
                  className="text-xs font-medium text-brand-600 hover:text-brand-700 dark:text-brand-400"
                >
                  Forgot password?
                </a>
              }
              trailing={
                <button
                  type="button"
                  onClick={() => setShowPassword((v) => !v)}
                  className="flex size-8 items-center justify-center rounded-lg text-slate-400 hover:bg-slate-100 hover:text-slate-600 dark:hover:bg-slate-800"
                  aria-label={showPassword ? 'Hide password' : 'Show password'}
                >
                  {showPassword ? <EyeOff className="size-4" /> : <Eye className="size-4" />}
                </button>
              }
              {...register('password')}
            />

            <label className="flex cursor-pointer select-none items-center gap-2.5 text-sm text-slate-600 dark:text-slate-400">
              <input
                type="checkbox"
                className="size-4 rounded border-slate-300 accent-brand-500"
                {...register('rememberMe')}
              />
              Keep me signed in
            </label>

            <Button type="submit" loading={login.isPending} className="w-full">
              {login.isPending ? 'Signing in…' : 'Sign in'}
            </Button>
          </form>

          <p className="mt-8 flex items-center justify-center gap-1.5 text-xs text-slate-400">
            <ShieldCheck className="size-3.5" />
            Your session is protected with secure, httpOnly cookies.
          </p>
        </div>
      </main>
    </div>
  )
}

/** Decorative left-side panel, hidden on small screens. */
function BrandPanel() {
  return (
    <aside className="relative hidden overflow-hidden bg-slate-950 p-12 lg:flex lg:flex-col lg:justify-between">
      {/* Gradient glows + grid */}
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
        {/* Balance card */}
        <div className="animate-float rounded-2xl border border-white/10 bg-white/5 p-6 shadow-2xl backdrop-blur-xl">
          <p className="text-sm text-slate-400">Total balance</p>
          <p className="mt-1 text-3xl font-semibold tracking-tight text-white">$24,583.40</p>
          <p className="mt-1 inline-flex items-center gap-1 text-sm font-medium text-brand-400">
            <ArrowUpRight className="size-4" /> +12.4% this month
          </p>
          <Sparkline />
        </div>

        {/* Floating transaction chips */}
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
