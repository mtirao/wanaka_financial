import { zodResolver } from '@hookform/resolvers/zod'
import { Lock, Trash2 } from 'lucide-react'
import { useForm } from 'react-hook-form'
import { useNavigate } from 'react-router-dom'
import { Alert } from '@/components/ui/Alert'
import { Button } from '@/components/ui/Button'
import { Dialog, DialogActions } from '@/components/ui/Dialog'
import { TextField } from '@/components/ui/TextField'
import { ApiError } from '@/lib/http'
import { deleteAccountSchema, type DeleteAccountFormValues } from '@/features/auth/schema'
import { useDeleteAccount } from '@/features/auth/useAuth'

export function DeleteAccountDialog({ open, onClose }: { open: boolean; onClose: () => void }) {
  const navigate = useNavigate()
  const deleteAccount = useDeleteAccount()

  const {
    register,
    handleSubmit,
    setError,
    reset,
    formState: { errors },
  } = useForm<DeleteAccountFormValues>({
    resolver: zodResolver(deleteAccountSchema),
    defaultValues: { password: '', confirmText: '' },
  })

  const handleClose = () => {
    reset()
    deleteAccount.reset()
    onClose()
  }

  const onSubmit = handleSubmit((values) => {
    deleteAccount.mutate(values.password, {
      onSuccess: () => {
        handleClose()
        navigate('/login', {
          replace: true,
          state: { notice: 'Your account and all associated data have been permanently deleted.' },
        })
      },
      onError: (err) => {
        if (err instanceof ApiError && err.fields?.password) {
          setError('password', { message: err.fields.password })
        }
      },
    })
  })

  return (
    <Dialog
      open={open}
      onClose={handleClose}
      title="Delete your account"
      description="This permanently removes your account, assets, debts, valuations, expenses, shopping lists, nudges, investor profile, and active sessions. This cannot be undone."
    >
      {deleteAccount.isError && <Alert className="mb-4">{deleteAccount.error.message}</Alert>}

      <form onSubmit={onSubmit} noValidate className="space-y-4">
        <TextField
          label="Current password"
          type="password"
          autoComplete="current-password"
          icon={Lock}
          error={errors.password?.message}
          {...register('password')}
        />

        <TextField
          label="Type DELETE to confirm"
          type="text"
          autoCapitalize="characters"
          spellCheck={false}
          placeholder="DELETE"
          error={errors.confirmText?.message}
          {...register('confirmText')}
        />

        <DialogActions>
          <Button type="button" variant="secondary" onClick={handleClose}>
            Cancel
          </Button>
          <Button type="submit" variant="danger" loading={deleteAccount.isPending}>
            <Trash2 className="size-4" aria-hidden />
            {deleteAccount.isPending ? 'Deleting…' : 'Delete permanently'}
          </Button>
        </DialogActions>
      </form>
    </Dialog>
  )
}
