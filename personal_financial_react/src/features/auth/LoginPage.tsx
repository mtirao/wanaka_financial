import { zodResolver } from '@hookform/resolvers/zod'
import { Eye, EyeOff, Lock, Mail, ShieldCheck } from 'lucide-react'
import { useState } from 'react'
import { useForm } from 'react-hook-form'
import { Link, useLocation, useNavigate, type Location } from 'react-router-dom'
import { Alert } from '@/components/ui/Alert'
import { Button } from '@/components/ui/Button'
import { TextField } from '@/components/ui/TextField'
import { AuthShell } from './AuthShell'
import { loginSchema, type LoginFormValues } from './schema'
import { useAuthConfig, useLogin } from './useAuth'

interface LoginLocationState {
  from?: Location
  notice?: string
}

export function LoginPage() {
  const navigate = useNavigate()
  const location = useLocation()
  const state = (location.state as LoginLocationState | null) ?? null
  const rawFrom = state?.from?.pathname
  const from = rawFrom && rawFrom !== '/' && rawFrom !== '/login' ? rawFrom : '/overview'

  const [showPassword, setShowPassword] = useState(false)
  const login = useLogin()
  const { data: authConfig } = useAuthConfig()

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

  const canRegister = authConfig ? authConfig.registrationMode !== 'closed' : true

  return (
    <AuthShell>
      <div className="mb-8 space-y-2">
        <h1 className="text-3xl font-bold tracking-tight">Welcome back</h1>
        <p className="text-sm text-slate-500 dark:text-slate-400">
          Sign in to keep track of your money.
        </p>
      </div>

      {state?.notice && !login.isError && (
        <Alert variant="success" className="mb-6">
          {state.notice}
        </Alert>
      )}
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
            <Link
              to="/forgot-password"
              className="text-xs font-medium text-brand-600 hover:text-brand-700 dark:text-brand-400"
            >
              Forgot password?
            </Link>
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

      {canRegister && (
        <p className="mt-6 text-center text-sm text-slate-500 dark:text-slate-400">
          New here?{' '}
          <Link
            to="/register"
            className="font-medium text-brand-600 hover:text-brand-700 dark:text-brand-400"
          >
            Create an account
          </Link>
        </p>
      )}

      <p className="mt-6 flex items-center justify-center gap-1.5 text-xs text-slate-400">
        <ShieldCheck className="size-3.5" />
        Your session is protected with secure, httpOnly cookies.
      </p>

      <p className="mt-3 flex items-center justify-center gap-3 text-xs text-slate-400">
        <Link to="/privacy" className="hover:text-slate-600 dark:hover:text-slate-200">
          Privacy Policy
        </Link>
        <span aria-hidden>·</span>
        <Link to="/terms" className="hover:text-slate-600 dark:hover:text-slate-200">
          Terms of Service
        </Link>
      </p>
    </AuthShell>
  )
}
