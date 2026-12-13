import { Alert } from './Alert'
import { Button } from './Button'
import { Dialog, DialogActions } from './Dialog'

interface ConfirmDialogProps {
  open: boolean
  onClose: () => void
  onConfirm: () => void
  title: string
  description: string
  confirmLabel: string
  loading?: boolean
  error?: string
}

export function ConfirmDialog({
  open,
  onClose,
  onConfirm,
  title,
  description,
  confirmLabel,
  loading,
  error,
}: ConfirmDialogProps) {
  return (
    <Dialog open={open} onClose={onClose} title={title} description={description}>
      {error && <Alert>{error}</Alert>}
      <DialogActions>
        <Button variant="secondary" onClick={onClose}>
          Cancel
        </Button>
        <Button
          loading={loading}
          onClick={onConfirm}
          className="bg-none bg-rose-600 shadow-rose-600/25 hover:bg-rose-700 hover:shadow-rose-600/40"
        >
          {confirmLabel}
        </Button>
      </DialogActions>
    </Dialog>
  )
}
