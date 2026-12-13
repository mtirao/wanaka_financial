import { zodResolver } from '@hookform/resolvers/zod'
import { MapPin, Store as StoreIcon, Trash } from 'lucide-react'
import { useState } from 'react'
import { useForm } from 'react-hook-form'
import { Alert } from '@/components/ui/Alert'
import { Button } from '@/components/ui/Button'
import { Dialog } from '@/components/ui/Dialog'
import { TextField } from '@/components/ui/TextField'
import { emptyToNull } from '@/features/assets/schema'
import { useCreateStore, useDeleteStore, useUpdateStore } from '../hooks'
import { storeSchema, type StoreFormValues } from '../schema'
import type { Store } from '../types'

interface StoreDialogProps {
  open: boolean
  onClose: () => void
  store?: Store
  onCreated?: (store: Store) => void
}

/**
 * Create or edit a store with a manual address. Map selection is intentionally
 * omitted on the React web app (coordinates saved from the Apple app are preserved).
 */
export function StoreDialog({ open, onClose, store, onCreated }: StoreDialogProps) {
  return (
    <Dialog
      open={open}
      onClose={onClose}
      title={store ? 'Edit store' : 'Add a store'}
      description={store ? 'Update the store name or address.' : 'Save a store where you shop.'}
    >
      <StoreForm key={store?.id ?? 'new'} store={store} onDone={onClose} onCreated={onCreated} />
    </Dialog>
  )
}

function StoreForm({
  store,
  onDone,
  onCreated,
}: {
  store?: Store
  onDone: () => void
  onCreated?: (store: Store) => void
}) {
  const create = useCreateStore()
  const update = useUpdateStore(store?.id ?? '')
  const remove = useDeleteStore()
  const [confirming, setConfirming] = useState(false)

  const {
    register,
    handleSubmit,
    formState: { errors },
  } = useForm<StoreFormValues>({
    resolver: zodResolver(storeSchema),
    defaultValues: {
      name: store?.name ?? '',
      address: store?.address ?? '',
    },
  })

  const mutation = store ? update : create
  const error = mutation.isError
    ? mutation.error.message
    : remove.isError
      ? remove.error.message
      : undefined

  const submit = handleSubmit((values) => {
    const payload = {
      name: values.name.trim(),
      address: emptyToNull(values.address ?? ''),
      // Preserve any coordinates saved from the Apple app; web does not pick on a map.
      latitude: store?.latitude ?? null,
      longitude: store?.longitude ?? null,
    }
    if (store) {
      update.mutate(payload, { onSuccess: onDone })
    } else {
      create.mutate(payload, {
        onSuccess: (created) => {
          onCreated?.(created)
          onDone()
        },
      })
    }
  })

  return (
    <form onSubmit={submit} noValidate className="space-y-4">
      {error && <Alert>{error}</Alert>}
      <TextField
        label="Store name"
        placeholder="e.g. Walmart, Costco, Local Market"
        icon={StoreIcon}
        error={errors.name?.message}
        autoFocus
        {...register('name')}
      />
      <TextField
        label="Address (optional)"
        placeholder="e.g. 100 Main St, Springfield"
        icon={MapPin}
        error={errors.address?.message}
        {...register('address')}
      />
      <p className="text-xs text-slate-500 dark:text-slate-400">
        Enter the street address manually here. To pick a location on a map, edit this store in the
        iPhone, iPad, or Mac app.
      </p>
      <div className="mt-6 flex items-center gap-3">
        {store &&
          (confirming ? (
            <Button
              type="button"
              loading={remove.isPending}
              onClick={() => remove.mutate(store.id, { onSuccess: onDone })}
              className="bg-none bg-rose-600 shadow-rose-600/25 hover:bg-rose-700 hover:shadow-rose-600/40"
            >
              Confirm delete
            </Button>
          ) : (
            <Button
              type="button"
              variant="ghost"
              className="px-3 text-rose-600 hover:text-rose-700 dark:text-rose-400"
              onClick={() => setConfirming(true)}
            >
              <Trash className="size-4" /> Delete
            </Button>
          ))}
        <div className="ml-auto flex gap-3">
          <Button type="button" variant="secondary" onClick={onDone}>
            Cancel
          </Button>
          <Button type="submit" loading={mutation.isPending}>
            {store ? 'Save changes' : 'Save store'}
          </Button>
        </div>
      </div>
    </form>
  )
}
