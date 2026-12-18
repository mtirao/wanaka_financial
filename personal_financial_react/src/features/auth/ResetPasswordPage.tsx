import { zodResolver } from '@hookform/resolvers/zod'
import { Eye, EyeOff, KeyRound, Lock } from 'lucide-react'
import { useState } from 'react'
import { useForm } from 'react-hook-form'
import { useNavigate, useSearchParams } from 'react-router-dom'
import { Alert } from '@/components/ui/Alert'
import { Button } from '@/components/ui/Button'
import { TextField } from '@/components/ui/TextField'
import { AuthShell } from './AuthShell'
import { resetPasswordSchema, type ResetPasswordFormValues } from './schema'
import { useResetPassword } from './useAuth'

export function ResetPasswordPage() {
  const navigate = useNavigate()
  const [searchParams] = useSearchParams()
  const initialToken = searchParams.get('token') ?? ''
  const [showPassword, setShowPassword] = useState(false)
  const reset = useResetPassword()

  const {
    register,
    handleSubmit,
    formState: { errors },
  } = useForm<ResetPasswordFormValues>({
    resolver: zodResolver(resetPasswordSchema),
    defaultValues: { token: initialToken, newPassword: '', confirmPassword: '' },
  })

  const onSubmit = handleSubmit((values) => {
    reset.mutate(
      { token: values.token, newPassword: values.newPassword },
      {
        onSuccess: () =>
          navigate('/login', {
            replace: true,
            state: {
              notice:
                'Your password has been updated and all previous sessions were signed out. Sign in with your new password.',
            },
          }),
      },
    )
  })

  return (
    <AuthShell backTo="/login" backLabel="Back to sign in">
      <div className="mb-8 space-y-2">
        <h1 className="text-3xl font-bold tracking-tight">Choose a new password</h1>
        <p className="text-sm text-slate-500 dark:text-slate-400">
          Pick a strong password (at least 8 characters). This will sign out all existing sessions.
        </p>
      </div>

      {reset.isError && <Alert className="mb-6">{reset.error.message}</Alert>}

      <form onSubmit={onSubmit} noValidate className="space-y-4">
        {!initialToken && (
          <TextField
            label="Reset token"
            type="text"
            autoCapitalize="none"
            spellCheck={false}
            placeholder="Paste token from your reset email"
            icon={KeyRound}
            error={errors.token?.message}
            autoFocus
            {...register('token')}
          />
        )}

        <TextField
          label="New password"
          type={showPassword ? 'text' : 'password'}
          autoComplete="new-password"
          placeholder="At least 8 characters"
          icon={Lock}
          error={errors.newPassword?.message}
          autoFocus={Boolean(initialToken)}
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
          {...register('newPassword')}
        />

        <TextField
          label="Confirm new password"
          type={showPassword ? 'text' : 'password'}
          autoComplete="new-password"
          placeholder="Repeat your new password"
          icon={Lock}
          error={errors.confirmPassword?.message}
          {...register('confirmPassword')}
        />

        <Button type="submit" loading={reset.isPending} className="w-full">
          {reset.isPending ? 'Updating password…' : 'Update password'}
        </Button>
      </form>
    </AuthShell>
  )
}
