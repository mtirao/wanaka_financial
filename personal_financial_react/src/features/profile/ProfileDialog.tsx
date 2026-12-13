import { zodResolver } from '@hookform/resolvers/zod'
import { Building, House, Mail, Phone, Smartphone, User } from 'lucide-react'
import { useForm } from 'react-hook-form'
import { Alert } from '@/components/ui/Alert'
import { Button } from '@/components/ui/Button'
import { Dialog, DialogActions } from '@/components/ui/Dialog'
import { SelectField } from '@/components/ui/SelectField'
import { TextField } from '@/components/ui/TextField'
import { ApiError } from '@/lib/http'
import { useSaveProfile } from './hooks'
import { GENDER_OPTIONS, profileSchema, type ProfileFormValues } from './schema'
import type { Profile } from './types'

const EMPTY: Profile = {
  firstname: '',
  lastname: '',
  email: '',
  cellphone: '',
  phone: '',
  gender: '',
  address: '',
  city: '',
}

interface ProfileDialogProps {
  open: boolean
  onClose: () => void
  /** The current profile to edit; null creates a new one. */
  profile: Profile | null
  /** Pre-filled values for a new profile (e.g. the sign-in email). */
  initial?: Partial<Profile>
}

export function ProfileDialog({ open, onClose, profile, initial }: ProfileDialogProps) {
  return (
    <Dialog
      open={open}
      onClose={onClose}
      size="lg"
      title={profile ? 'Edit profile' : 'Create your profile'}
      description={
        profile ? undefined : 'Add your name and contact details. Only your name is required.'
      }
    >
      <ProfileForm profile={profile} initial={initial} onDone={onClose} />
    </Dialog>
  )
}

function ProfileForm({
  profile,
  initial,
  onDone,
}: {
  profile: Profile | null
  initial?: Partial<Profile>
  onDone: () => void
}) {
  const mode = profile ? 'update' : 'create'
  const save = useSaveProfile(mode)
  const defaults = profile ?? { ...EMPTY, ...initial }
  const {
    register,
    handleSubmit,
    formState: { errors },
  } = useForm<ProfileFormValues>({ resolver: zodResolver(profileSchema), defaultValues: defaults })

  // Keep a stored value that isn't one of the standard options selectable.
  const genderOptions = [
    { value: '', label: 'Not set' },
    ...[...GENDER_OPTIONS, ...(defaults.gender && !GENDER_OPTIONS.some((g) => g === defaults.gender) ? [defaults.gender] : [])].map(
      (g) => ({ value: g, label: g }),
    ),
  ]

  const onSubmit = handleSubmit((values) => save.mutate(values, { onSuccess: onDone }))

  return (
    <form onSubmit={onSubmit} noValidate className="space-y-4">
      {save.isError && <Alert>{saveErrorMessage(save.error, mode)}</Alert>}
      <div className="grid gap-4 sm:grid-cols-2">
        <TextField
          label="First name"
          autoComplete="given-name"
          icon={User}
          error={errors.firstname?.message}
          {...register('firstname')}
        />
        <TextField
          label="Last name"
          autoComplete="family-name"
          error={errors.lastname?.message}
          {...register('lastname')}
        />
      </div>
      <TextField
        label="Email"
        type="email"
        autoComplete="email"
        placeholder="you@example.com"
        icon={Mail}
        error={errors.email?.message}
        {...register('email')}
      />
      <div className="grid gap-4 sm:grid-cols-2">
        <TextField
          label="Mobile"
          type="tel"
          autoComplete="tel"
          placeholder="+1 555 0100"
          icon={Smartphone}
          error={errors.cellphone?.message}
          {...register('cellphone')}
        />
        <TextField
          label="Phone"
          type="tel"
          icon={Phone}
          error={errors.phone?.message}
          {...register('phone')}
        />
      </div>
      <SelectField
        label="Gender"
        options={genderOptions}
        error={errors.gender?.message}
        {...register('gender')}
      />
      <div className="grid gap-4 sm:grid-cols-[2fr_1fr]">
        <TextField
          label="Address"
          autoComplete="street-address"
          icon={House}
          error={errors.address?.message}
          {...register('address')}
        />
        <TextField
          label="City"
          autoComplete="address-level2"
          icon={Building}
          error={errors.city?.message}
          {...register('city')}
        />
      </div>
      <DialogActions>
        <Button type="button" variant="secondary" onClick={onDone}>
          Cancel
        </Button>
        <Button type="submit" loading={save.isPending}>
          {mode === 'create' ? 'Create profile' : 'Save changes'}
        </Button>
      </DialogActions>
    </form>
  )
}

function saveErrorMessage(error: Error, mode: 'create' | 'update') {
  if (error instanceof ApiError) {
    if (error.status === 409) return 'You already have a profile. Close this to see it, then edit it.'
    if (error.status === 404 && mode === 'update')
      return 'Your profile no longer exists. Close this to create it again.'
    if (error.status === undefined || error.status >= 500)
      return 'The profile service is unavailable right now. Please try again in a moment.'
  }
  return error.message
}
