import { zodResolver } from '@hookform/resolvers/zod'
import { Eye, EyeOff, KeyRound, Lock, Mail } from 'lucide-react'
import { useState } from 'react'
import { useForm } from 'react-hook-form'
import { Link, useNavigate, useSearchParams } from 'react-router-dom'
import { Alert } from '@/components/ui/Alert'
import { Button } from '@/components/ui/Button'
import { TextField } from '@/components/ui/TextField'
import { ApiError } from '@/lib/http'
import { AuthShell } from './AuthShell'
import { registerSchema, type RegisterFormValues } from './schema'
import { useAuthConfig, useRegister } from './useAuth'

export function RegisterPage() {
  const navigate = useNavigate()
  const [searchParams] = useSearchParams()
  const initialInvite = (searchParams.get('invite') ?? '').trim()
  const [showPassword, setShowPassword] = useState(false)
  const [pendingVerificationEmail, setPendingVerificationEmail] = useState<string | null>(null)
  const { data: authConfig } = useAuthConfig()
  const registerMutation = useRegister()

  const mode = authConfig?.registrationMode ?? 'invite'

  const {
    register,
    handleSubmit,
    setError,
    formState: { errors },
  } = useForm<RegisterFormValues>({
    resolver: zodResolver(registerSchema),
    defaultValues: {
      email: '',
      password: '',
      confirmPassword: '',
      inviteCode: initialInvite,
      rememberMe: true,
    },
  })

  const onSubmit = handleSubmit((values) => {
    if (mode === 'invite' && !values.inviteCode?.trim()) {
      setError('inviteCode', { message: 'An invite code is required for beta registration' })
      return
    }
    registerMutation.mutate(
      {
        email: values.email,
        password: values.password,
        inviteCode: mode === 'invite' ? values.inviteCode : undefined,
        rememberMe: values.rememberMe,
      },
      {
        onSuccess: (result) => {
          if (result.signedIn) {
            navigate('/overview', { replace: true })
          } else {
            setPendingVerificationEmail(result.user.email || values.email)
          }
        },
        onError: (err) => {
          if (err instanceof ApiError) {
            if (err.fields?.inviteCode) {
              setError('inviteCode', { message: err.fields.inviteCode })
            }
            if (err.fields?.email) {
              setError('email', { message: err.fields.email })
            }
            if (err.fields?.password) {
              setError('password', { message: err.fields.password })
            }
          }
        },
      },
    )
  })

  if (mode === 'closed') {
    return (
      <AuthShell backTo="/login" backLabel="Back to sign in">
        <div className="space-y-4">
          <h1 className="text-3xl font-bold tracking-tight">Registration closed</h1>
          <p className="text-sm text-slate-500 dark:text-slate-400">
            New account sign-ups are currently disabled on this server. Contact an administrator if
            you need access.
          </p>
          <Link to="/login" className="block">
            <Button className="w-full">Back to sign in</Button>
          </Link>
        </div>
      </AuthShell>
    )
  }

  if (pendingVerificationEmail) {
    return (
      <AuthShell backTo="/login" backLabel="Back to sign in">
        <div className="space-y-5">
          <div className="space-y-2">
            <h1 className="text-3xl font-bold tracking-tight">Check your inbox</h1>
            <p className="text-sm text-slate-500 dark:text-slate-400">
              We sent a verification link to{' '}
              <span className="font-medium text-slate-900 dark:text-white">
                {pendingVerificationEmail}
              </span>
              . Open it within 24 hours to verify your account, then sign in.
            </p>
          </div>
          <Alert variant="success">Account created. Verify your email before signing in.</Alert>
          <Link to="/login" className="block">
            <Button className="w-full">Go to sign in</Button>
          </Link>
        </div>
      </AuthShell>
    )
  }

  return (
    <AuthShell backTo="/login" backLabel="Back to sign in">
      <div className="mb-8 space-y-2">
        <h1 className="text-3xl font-bold tracking-tight">Create account</h1>
        <p className="text-sm text-slate-500 dark:text-slate-400">
          {mode === 'invite'
            ? 'Enter your beta invite code and email to get started.'
            : 'Start tracking your net worth, assets, and spending.'}
        </p>
      </div>

      {registerMutation.isError && <Alert className="mb-6">{registerMutation.error.message}</Alert>}

      <form onSubmit={onSubmit} noValidate className="space-y-4">
        {mode === 'invite' && (
          <TextField
            label="Invite code"
            type="text"
            autoCapitalize="characters"
            spellCheck={false}
            placeholder="WNK-XXXX-XXXX"
            icon={KeyRound}
            error={errors.inviteCode?.message}
            autoFocus
            {...register('inviteCode')}
          />
        )}

        <TextField
          label="Email"
          type="email"
          autoComplete="email"
          autoCapitalize="none"
          spellCheck={false}
          placeholder="you@example.com"
          icon={Mail}
          error={errors.email?.message}
          autoFocus={mode !== 'invite'}
          {...register('email')}
        />

        <TextField
          label="Password"
          type={showPassword ? 'text' : 'password'}
          autoComplete="new-password"
          placeholder="At least 8 characters"
          icon={Lock}
          error={errors.password?.message}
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

        <TextField
          label="Confirm password"
          type={showPassword ? 'text' : 'password'}
          autoComplete="new-password"
          placeholder="Repeat your password"
          icon={Lock}
          error={errors.confirmPassword?.message}
          {...register('confirmPassword')}
        />

        <label className="flex cursor-pointer select-none items-center gap-2.5 text-sm text-slate-600 dark:text-slate-400">
          <input
            type="checkbox"
            className="size-4 rounded border-slate-300 accent-brand-500"
            {...register('rememberMe')}
          />
          Keep me signed in
        </label>

        <Button type="submit" loading={registerMutation.isPending} className="w-full">
          {registerMutation.isPending ? 'Creating account…' : 'Create account'}
        </Button>

        <p className="text-center text-xs text-slate-500 dark:text-slate-400">
          By creating an account, you agree to our{' '}
          <Link to="/terms" className="font-medium text-brand-600 hover:text-brand-700 dark:text-brand-400">
            Terms of Service
          </Link>{' '}
          and{' '}
          <Link to="/privacy" className="font-medium text-brand-600 hover:text-brand-700 dark:text-brand-400">
            Privacy Policy
          </Link>
          .
        </p>
      </form>

      <p className="mt-6 text-center text-sm text-slate-500 dark:text-slate-400">
        Already have an account?{' '}
        <Link
          to="/login"
          className="font-medium text-brand-600 hover:text-brand-700 dark:text-brand-400"
        >
          Sign in
        </Link>
      </p>
    </AuthShell>
  )
}
