import {
  CheckCircle2,
  Download,
  FileText,
  House,
  IdCard,
  KeyRound,
  LogOut,
  Mail,
  MapPin,
  Pencil,
  Phone,
  Plus,
  ShieldAlert,
  ShieldCheck,
  Smartphone,
  Trash2,
  User,
  UserRound,
} from 'lucide-react'
import { useState, type ReactNode } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { Alert } from '@/components/ui/Alert'
import { Button } from '@/components/ui/Button'
import { Card } from '@/components/ui/Card'
import { Dialog, DialogActions } from '@/components/ui/Dialog'
import { EmptyState, ErrorState, PageLoader } from '@/components/ui/PageStates'
import {
  useCurrentUser,
  useExportAccountData,
  useLogoutAll,
  useResendVerification,
} from '@/features/auth/useAuth'
import { ChangePasswordDialog } from './ChangePasswordDialog'
import { DeleteAccountDialog } from './DeleteAccountDialog'
import { displayName, initialsOf, useProfile } from './hooks'
import { ProfileDialog } from './ProfileDialog'
import type { Profile } from './types'

export function ProfilePage() {
  const navigate = useNavigate()
  const { data: user } = useCurrentUser()
  const { data: profile, isPending, isError, error, refetch } = useProfile()
  const [editing, setEditing] = useState(false)
  const [changingPassword, setChangingPassword] = useState(false)
  const [confirmLogoutAll, setConfirmLogoutAll] = useState(false)
  const [deletingAccount, setDeletingAccount] = useState(false)

  const resendVerification = useResendVerification()
  const logoutAll = useLogoutAll()
  const exportData = useExportAccountData()
  const [exportedFilename, setExportedFilename] = useState<string | null>(null)

  const handleExportData = () => {
    setExportedFilename(null)
    exportData.mutate(undefined, {
      onSuccess: ({ data, filename }) => {
        const blob = new Blob([JSON.stringify(data, null, 2)], { type: 'application/json;charset=utf-8' })
        const url = URL.createObjectURL(blob)
        const anchor = document.createElement('a')
        anchor.href = url
        anchor.download = filename
        document.body.appendChild(anchor)
        anchor.click()
        anchor.remove()
        URL.revokeObjectURL(url)
        setExportedFilename(filename)
      },
    })
  }

  let content: ReactNode
  if (isPending) content = <PageLoader />
  else if (isError) content = <ErrorState message={error.message} onRetry={() => refetch()} />
  else if (profile === null)
    content = (
      <EmptyState
        icon={<UserRound className="size-7" />}
        title="No profile yet"
        description="Add your name and contact details so they show up across the app."
        action={
          <Button onClick={() => setEditing(true)}>
            <Plus className="size-4" /> Create profile
          </Button>
        }
      />
    )
  else content = <ProfileDetails profile={profile} />

  return (
    <>
      <div className="mb-8 flex flex-wrap items-end justify-between gap-4">
        <div>
          <h1 className="text-2xl font-bold tracking-tight sm:text-3xl">Your profile</h1>
          <p className="mt-1 text-sm text-slate-500 dark:text-slate-400">
            Personal details, security controls, and account settings.
          </p>
        </div>
        {profile && (
          <Button variant="secondary" onClick={() => setEditing(true)}>
            <Pencil className="size-4" /> Edit profile
          </Button>
        )}
      </div>

      <div className="space-y-6">
        {content}

        {user && (
          <>
            <Card className="p-5 sm:p-6">
              <div className="flex flex-wrap items-center justify-between gap-3">
                <h2 className="font-semibold">Account</h2>
                {user.emailVerified ? (
                  <span className="inline-flex items-center gap-1.5 rounded-full bg-emerald-50 px-2.5 py-1 text-xs font-medium text-emerald-700 dark:bg-emerald-950/50 dark:text-emerald-300">
                    <CheckCircle2 className="size-3.5" aria-hidden /> Email verified
                  </span>
                ) : (
                  <span className="inline-flex items-center gap-1.5 rounded-full bg-amber-50 px-2.5 py-1 text-xs font-medium text-amber-800 dark:bg-amber-950/50 dark:text-amber-300">
                    <ShieldAlert className="size-3.5" aria-hidden /> Email not verified
                  </span>
                )}
              </div>

              <dl className="mt-4 grid gap-4 sm:grid-cols-2">
                <Field icon={User} label="Signed in as" value={user.email || user.name} />
                <Field icon={IdCard} label="User ID" value={user.id} mono />
              </dl>

              {!user.emailVerified && (
                <div className="mt-4 space-y-3 border-t border-slate-100 pt-4 dark:border-slate-800">
                  {resendVerification.isSuccess && (
                    <Alert variant="success">
                      Verification email sent. Check your inbox and open the link within 24 hours.
                    </Alert>
                  )}
                  {resendVerification.isError && <Alert>{resendVerification.error.message}</Alert>}
                  <Button
                    variant="secondary"
                    loading={resendVerification.isPending}
                    onClick={() => resendVerification.mutate()}
                  >
                    <Mail className="size-4" aria-hidden />
                    {resendVerification.isPending ? 'Sending…' : 'Resend verification email'}
                  </Button>
                </div>
              )}
            </Card>

            <Card className="p-5 sm:p-6">
              <h2 className="font-semibold">Security</h2>
              <p className="mt-1 text-sm text-slate-500 dark:text-slate-400">
                Manage your password and active sessions across devices.
              </p>

              <div className="mt-4 flex flex-wrap gap-3">
                <Button variant="secondary" onClick={() => setChangingPassword(true)}>
                  <KeyRound className="size-4" aria-hidden /> Change password
                </Button>
                <Button variant="secondary" onClick={() => setConfirmLogoutAll(true)}>
                  <LogOut className="size-4" aria-hidden /> Sign out everywhere
                </Button>
              </div>
            </Card>

            <Card className="p-5 sm:p-6">
              <h2 className="font-semibold">Data &amp; privacy</h2>
              <p className="mt-1 text-sm text-slate-500 dark:text-slate-400">
                Download a portable JSON copy of all your personal and financial data, or review our
                legal documents.
              </p>

              {exportedFilename && !exportData.isError && (
                <Alert variant="success" className="mt-4">
                  Downloaded <span className="font-mono text-xs">{exportedFilename}</span>.
                </Alert>
              )}
              {exportData.isError && <Alert className="mt-4">{exportData.error.message}</Alert>}

              <div className="mt-4 flex flex-wrap items-center gap-3">
                <Button variant="secondary" loading={exportData.isPending} onClick={handleExportData}>
                  <Download className="size-4" aria-hidden />
                  {exportData.isPending ? 'Preparing export…' : 'Export my data (JSON)'}
                </Button>
                <Link
                  to="/privacy"
                  className="inline-flex h-10 items-center gap-1.5 rounded-xl px-3 text-sm font-medium text-slate-600 transition-colors hover:bg-slate-100 hover:text-slate-900 dark:text-slate-300 dark:hover:bg-slate-800 dark:hover:text-white"
                >
                  <ShieldCheck className="size-4" aria-hidden /> Privacy Policy
                </Link>
                <Link
                  to="/terms"
                  className="inline-flex h-10 items-center gap-1.5 rounded-xl px-3 text-sm font-medium text-slate-600 transition-colors hover:bg-slate-100 hover:text-slate-900 dark:text-slate-300 dark:hover:bg-slate-800 dark:hover:text-white"
                >
                  <FileText className="size-4" aria-hidden /> Terms of Service
                </Link>
              </div>
            </Card>

            <Card className="border-rose-200/80 p-5 sm:p-6 dark:border-rose-900/50">
              <h2 className="font-semibold text-rose-700 dark:text-rose-400">Danger zone</h2>
              <p className="mt-1 text-sm text-slate-500 dark:text-slate-400">
                Permanently delete your account and erase all financial data, valuations, expenses,
                shopping lists, and settings.
              </p>
              <div className="mt-4">
                <Button variant="danger" onClick={() => setDeletingAccount(true)}>
                  <Trash2 className="size-4" aria-hidden /> Delete account
                </Button>
              </div>
            </Card>
          </>
        )}
      </div>

      {profile !== undefined && (
        <ProfileDialog
          open={editing}
          onClose={() => setEditing(false)}
          profile={profile}
          initial={{ email: user?.email ?? '' }}
        />
      )}

      <ChangePasswordDialog open={changingPassword} onClose={() => setChangingPassword(false)} />
      <DeleteAccountDialog open={deletingAccount} onClose={() => setDeletingAccount(false)} />

      <Dialog
        open={confirmLogoutAll}
        onClose={() => setConfirmLogoutAll(false)}
        title="Sign out everywhere?"
        description="This immediately signs you out of every browser, phone, and computer where your account is active."
      >
        {logoutAll.isError && <Alert className="mb-4">{logoutAll.error.message}</Alert>}
        <DialogActions>
          <Button variant="secondary" onClick={() => setConfirmLogoutAll(false)}>
            Cancel
          </Button>
          <Button
            variant="danger"
            loading={logoutAll.isPending}
            onClick={() =>
              logoutAll.mutate(undefined, {
                onSuccess: () => {
                  setConfirmLogoutAll(false)
                  navigate('/login', {
                    replace: true,
                    state: { notice: 'You have been signed out from all devices.' },
                  })
                },
              })
            }
          >
            Sign out everywhere
          </Button>
        </DialogActions>
      </Dialog>
    </>
  )
}

function ProfileDetails({ profile }: { profile: Profile }) {
  const name = displayName(profile, 'Unnamed')
  const location = [profile.address, profile.city].filter(Boolean).join(', ')

  return (
    <>
      <Card className="relative overflow-hidden p-5 sm:p-6">
        <div className="pointer-events-none absolute -right-12 -top-12 size-40 rounded-full bg-gradient-to-br from-brand-500/20 to-sky-500/20 blur-2xl" />
        <div className="relative flex items-center gap-4">
          <div
            className="flex size-16 shrink-0 items-center justify-center rounded-2xl bg-gradient-to-br from-brand-500 to-sky-500 text-xl font-semibold text-white"
            aria-hidden
          >
            {initialsOf(name)}
          </div>
          <div className="min-w-0">
            <p className="truncate text-xl font-semibold tracking-tight">{name}</p>
            {profile.email && (
              <p className="truncate text-sm text-slate-500 dark:text-slate-400">{profile.email}</p>
            )}
            {location && (
              <p className="mt-0.5 flex items-center gap-1 truncate text-sm text-slate-500 dark:text-slate-400">
                <MapPin className="size-3.5 shrink-0" aria-hidden /> {location}
              </p>
            )}
          </div>
        </div>
      </Card>

      <Card className="p-5 sm:p-6">
        <h2 className="font-semibold">Contact details</h2>
        <dl className="mt-4 grid gap-4 sm:grid-cols-2">
          <Field icon={Mail} label="Email" value={profile.email} />
          <Field icon={Smartphone} label="Mobile" value={profile.cellphone} />
          <Field icon={Phone} label="Phone" value={profile.phone} />
          <Field icon={UserRound} label="Gender" value={profile.gender} />
          <Field icon={House} label="Address" value={profile.address} />
          <Field icon={MapPin} label="City" value={profile.city} />
        </dl>
      </Card>
    </>
  )
}

function Field({
  icon: Icon,
  label,
  value,
  mono,
}: {
  icon: typeof Mail
  label: string
  value: string
  mono?: boolean
}) {
  return (
    <div className="flex items-start gap-3">
      <div className="flex size-9 shrink-0 items-center justify-center rounded-xl bg-slate-100 text-slate-500 dark:bg-slate-800 dark:text-slate-400">
        <Icon className="size-4" aria-hidden />
      </div>
      <div className="min-w-0">
        <dt className="text-xs font-medium text-slate-500 dark:text-slate-400">{label}</dt>
        <dd className={mono ? 'truncate font-mono text-sm' : 'truncate text-sm font-medium'}>
          {value || <span className="font-normal text-slate-400 dark:text-slate-500">Not set</span>}
        </dd>
      </div>
    </div>
  )
}
