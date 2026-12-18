import { zodResolver } from '@hookform/resolvers/zod'
import { Lock } from 'lucide-react'
import { useForm } from 'react-hook-form'
import { useNavigate } from 'react-router-dom'
import { Alert } from '@/components/ui/Alert'
import { Button } from '@/components/ui/Button'
import { Dialog, DialogActions } from '@/components/ui/Dialog'
import { TextField } from '@/components/ui/TextField'
import { ApiError } from '@/lib/http'
import { changePasswordSchema, type ChangePasswordFormValues } from '@/features/auth/schema'
import { useChangePassword } from '@/features/auth/useAuth'

export function ChangePasswordDialog({ open, onClose }: { open: boolean; onClose: () => void }) {
  const navigate = useNavigate()
  const changePassword = useChangePassword()

  const {
    register,
    handleSubmit,
    setError,
    reset,
    formState: { errors },
  } = useForm<ChangePasswordFormValues>({
    resolver: zodResolver(changePasswordSchema),
    defaultValues: { currentPassword: '', newPassword: '', confirmPassword: '' },
  })

  const handleClose = () => {
    reset()
    changePassword.reset()
    onClose()
  }

  const onSubmit = handleSubmit((values) => {
    changePassword.mutate(
      { currentPassword: values.currentPassword, newPassword: values.newPassword },
      {
        onSuccess: () => {
          handleClose()
          navigate('/login', {
            replace: true,
            state: {
              notice:
                'Password updated and all active sessions were signed out. Sign in with your new password.',
            },
          })
        },
        onError: (err) => {
          if (err instanceof ApiError) {
            if (err.fields?.currentPassword) {
              setError('currentPassword', { message: err.fields.currentPassword })
            }
            if (err.fields?.newPassword) {
              setError('newPassword', { message: err.fields.newPassword })
            }
          }
        },
      },
    )
  })

  return (
    <Dialog
      open={open}
      onClose={handleClose}
      title="Change password"
      description="For your security, changing your password signs out all active sessions."
    >
      {changePassword.isError && <Alert className="mb-4">{changePassword.error.message}</Alert>}

      <form onSubmit={onSubmit} noValidate className="space-y-4">
        <TextField
          label="Current password"
          type="password"
          autoComplete="current-password"
          icon={Lock}
          error={errors.currentPassword?.message}
          {...register('currentPassword')}
        />

        <TextField
          label="New password"
          type="password"
          autoComplete="new-password"
          placeholder="At least 8 characters"
          icon={Lock}
          error={errors.newPassword?.message}
          {...register('newPassword')}
        />

        <TextField
          label="Confirm new password"
          type="password"
          autoComplete="new-password"
          icon={Lock}
          error={errors.confirmPassword?.message}
          {...register('confirmPassword')}
        />

        <DialogActions>
          <Button type="button" variant="secondary" onClick={handleClose}>
            Cancel
          </Button>
          <Button type="submit" loading={changePassword.isPending}>
            {changePassword.isPending ? 'Updating…' : 'Update password'}
          </Button>
        </DialogActions>
      </form>
    </Dialog>
  )
}
