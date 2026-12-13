import { House, IdCard, Mail, MapPin, Pencil, Phone, Plus, Smartphone, User, UserRound } from 'lucide-react'
import { useState, type ReactNode } from 'react'
import { Button } from '@/components/ui/Button'
import { Card } from '@/components/ui/Card'
import { EmptyState, ErrorState, PageLoader } from '@/components/ui/PageStates'
import { useCurrentUser } from '@/features/auth/useAuth'
import { displayName, initialsOf, useProfile } from './hooks'
import { ProfileDialog } from './ProfileDialog'
import type { Profile } from './types'

export function ProfilePage() {
  const { data: user } = useCurrentUser()
  const { data: profile, isPending, isError, error, refetch } = useProfile()
  const [editing, setEditing] = useState(false)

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
            Personal details linked to your account.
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
          <Card className="p-5 sm:p-6">
            <h2 className="font-semibold">Account</h2>
            <dl className="mt-4 grid gap-4 sm:grid-cols-2">
              <Field icon={User} label="Signed in as" value={user.email || user.name} />
              <Field icon={IdCard} label="User ID" value={user.id} mono />
            </dl>
          </Card>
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
