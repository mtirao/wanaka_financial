import { Loader2 } from 'lucide-react'
import { useEffect, useRef } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { Alert } from '@/components/ui/Alert'
import { Button } from '@/components/ui/Button'
import { AuthShell } from './AuthShell'
import { useCurrentUser, useVerifyEmail } from './useAuth'

export function VerifyEmailPage() {
  const [searchParams] = useSearchParams()
  const token = (searchParams.get('token') ?? '').trim()
  const { data: user } = useCurrentUser()
  const verify = useVerifyEmail()
  const triggered = useRef(false)

  useEffect(() => {
    if (token && !triggered.current) {
      triggered.current = true
      verify.mutate(token)
    }
  }, [token, verify])

  const continueTo = user ? '/overview' : '/login'
  const continueLabel = user ? 'Continue to dashboard' : 'Continue to sign in'

  return (
    <AuthShell backTo={continueTo} backLabel={user ? 'Back to dashboard' : 'Back to sign in'}>
      <div className="space-y-6">
        <div className="space-y-2">
          <h1 className="text-3xl font-bold tracking-tight">Email verification</h1>
          <p className="text-sm text-slate-500 dark:text-slate-400">
            Confirming your email address for Wanaka Personal Financial.
          </p>
        </div>

        {!token ? (
          <Alert>Missing verification token. Open the link from your verification email.</Alert>
        ) : verify.isPending ? (
          <div className="flex items-center gap-3 rounded-xl border border-slate-200 bg-slate-50 p-4 text-sm text-slate-600 dark:border-slate-800 dark:bg-slate-900 dark:text-slate-300">
            <Loader2 className="size-4 animate-spin text-brand-500" aria-hidden />
            Verifying your email address…
          </div>
        ) : verify.isSuccess ? (
          <Alert variant="success">
            Your email address is verified. You’re all set to use your account.
          </Alert>
        ) : verify.isError ? (
          <Alert>{verify.error.message}</Alert>
        ) : null}

        <Link to={continueTo} className="block">
          <Button className="w-full">{continueLabel}</Button>
        </Link>
      </div>
    </AuthShell>
  )
}
