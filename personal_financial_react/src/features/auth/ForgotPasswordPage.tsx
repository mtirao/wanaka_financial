import { zodResolver } from '@hookform/resolvers/zod'
import { Mail } from 'lucide-react'
import { useState } from 'react'
import { useForm } from 'react-hook-form'
import { Link } from 'react-router-dom'
import { Alert } from '@/components/ui/Alert'
import { Button } from '@/components/ui/Button'
import { TextField } from '@/components/ui/TextField'
import { AuthShell } from './AuthShell'
import { forgotPasswordSchema, type ForgotPasswordFormValues } from './schema'
import { useForgotPassword } from './useAuth'

export function ForgotPasswordPage() {
  const [submittedEmail, setSubmittedEmail] = useState<string | null>(null)
  const forgot = useForgotPassword()

  const {
    register,
    handleSubmit,
    formState: { errors },
  } = useForm<ForgotPasswordFormValues>({
    resolver: zodResolver(forgotPasswordSchema),
    defaultValues: { email: '' },
  })

  const onSubmit = handleSubmit((values) => {
    forgot.mutate(values.email, {
      onSuccess: () => setSubmittedEmail(values.email),
    })
  })

  return (
    <AuthShell backTo="/login" backLabel="Back to sign in">
      <div className="mb-8 space-y-2">
        <h1 className="text-3xl font-bold tracking-tight">Reset your password</h1>
        <p className="text-sm text-slate-500 dark:text-slate-400">
          Enter your email address and we’ll send you a single-use reset link valid for 1 hour.
        </p>
      </div>

      {submittedEmail ? (
        <div className="space-y-5">
          <Alert variant="success">
            If an account exists for <strong>{submittedEmail}</strong>, a password reset link is on
            its way.
          </Alert>
          <div className="flex flex-col gap-3">
            <Link to="/reset-password" className="block">
              <Button variant="secondary" className="w-full">
                Have a reset token? Enter it here
              </Button>
            </Link>
            <Link to="/login" className="block">
              <Button className="w-full">Return to sign in</Button>
            </Link>
          </div>
        </div>
      ) : (
        <>
          {forgot.isError && <Alert className="mb-6">{forgot.error.message}</Alert>}

          <form onSubmit={onSubmit} noValidate className="space-y-5">
            <TextField
              label="Email address"
              type="email"
              autoComplete="email"
              autoCapitalize="none"
              spellCheck={false}
              placeholder="you@example.com"
              icon={Mail}
              error={errors.email?.message}
              autoFocus
              {...register('email')}
            />

            <Button type="submit" loading={forgot.isPending} className="w-full">
              {forgot.isPending ? 'Sending reset link…' : 'Send reset link'}
            </Button>
          </form>
        </>
      )}
    </AuthShell>
  )
}
