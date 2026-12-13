import { zodResolver } from '@hookform/resolvers/zod'
import { Package, Scale, Tag, Trash } from 'lucide-react'
import { useState } from 'react'
import { useForm } from 'react-hook-form'
import { Alert } from '@/components/ui/Alert'
import { Button } from '@/components/ui/Button'
import { Dialog } from '@/components/ui/Dialog'
import { SelectField } from '@/components/ui/SelectField'
import { TextField } from '@/components/ui/TextField'
import { emptyToNull } from '@/features/assets/schema'
import { useCreateProduct, useDeleteProduct, useUpdateProduct } from '../hooks'
import { productSchema, type ProductFormValues } from '../schema'
import { PRICING_UNITS, type Product } from '../types'
import { PRICING_UNIT_META } from '../units'

const unitOptions = PRICING_UNITS.map((u) => ({ value: u, label: PRICING_UNIT_META[u].label }))

interface ProductDialogProps {
  open: boolean
  onClose: () => void
  product?: Product
  initialName?: string
  onCreated?: (product: Product) => void
}

export function ProductDialog({ open, onClose, product, initialName, onCreated }: ProductDialogProps) {
  return (
    <Dialog
      open={open}
      onClose={onClose}
      title={product ? 'Edit product' : 'Add a product'}
      description={
        product
          ? 'Updates apply across your catalog and price comparisons.'
          : 'Products are reusable across shopping lists so you can compare prices across stores.'
      }
    >
      <ProductForm
        key={product?.id ?? `new-${initialName ?? ''}`}
        product={product}
        initialName={initialName}
        onDone={onClose}
        onCreated={onCreated}
      />
    </Dialog>
  )
}

function ProductForm({
  product,
  initialName,
  onDone,
  onCreated,
}: {
  product?: Product
  initialName?: string
  onDone: () => void
  onCreated?: (product: Product) => void
}) {
  const create = useCreateProduct()
  const update = useUpdateProduct(product?.id ?? '')
  const remove = useDeleteProduct()
  const [confirming, setConfirming] = useState(false)

  const {
    register,
    handleSubmit,
    formState: { errors },
  } = useForm<ProductFormValues>({
    resolver: zodResolver(productSchema),
    defaultValues: {
      name: product?.name ?? initialName ?? '',
      brand: product?.brand ?? '',
      presentation: product?.presentation ?? '',
      defaultUnit: product?.defaultUnit ?? 'unit',
    },
  })

  const mutation = product ? update : create
  const error = mutation.isError
    ? mutation.error.message
    : remove.isError
      ? remove.error.message
      : undefined

  const submit = handleSubmit((values) => {
    const payload = {
      name: values.name.trim(),
      brand: emptyToNull(values.brand ?? ''),
      presentation: emptyToNull(values.presentation ?? ''),
      defaultUnit: values.defaultUnit,
    }
    if (product) {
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
        label="Product name"
        placeholder="e.g. Honeycrisp Apples, Whole Milk, Ribeye Steak"
        icon={Package}
        error={errors.name?.message}
        autoFocus
        {...register('name')}
      />
      <div className="grid gap-3 sm:grid-cols-2">
        <TextField
          label="Brand / Provider (optional)"
          placeholder="e.g. Kirkland, Local Farm"
          icon={Tag}
          error={errors.brand?.message}
          {...register('brand')}
        />
        <TextField
          label="Presentation (optional)"
          placeholder="e.g. 1L carton, 500g pack, Bulk"
          icon={Scale}
          error={errors.presentation?.message}
          {...register('presentation')}
        />
      </div>
      <SelectField
        label="Default pricing unit"
        options={unitOptions}
        error={errors.defaultUnit?.message}
        {...register('defaultUnit')}
      />
      <p className="text-xs text-slate-500 dark:text-slate-400">
        For produce, meat, or cheese sold by weight, pick kg, g, lb, or oz so prices normalize cleanly
        across stores. You can still override the unit per list item.
      </p>
      <div className="mt-6 flex items-center gap-3">
        {product &&
          (confirming ? (
            <Button
              type="button"
              loading={remove.isPending}
              onClick={() => remove.mutate(product.id, { onSuccess: onDone })}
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
            {product ? 'Save changes' : 'Save product'}
          </Button>
        </div>
      </div>
    </form>
  )
}
