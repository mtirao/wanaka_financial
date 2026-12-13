import { ChartLine, ChevronLeft, Pencil, Plus, Sparkles, Trash2 } from 'lucide-react'
import { useState } from 'react'
import { Link, useLocation, useNavigate, useParams } from 'react-router-dom'
import { LineChart } from '@/components/charts/LineChart'
import { Alert } from '@/components/ui/Alert'
import { Button } from '@/components/ui/Button'
import { Card } from '@/components/ui/Card'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { ErrorState, PageLoader } from '@/components/ui/PageStates'
import { cn } from '@/lib/cn'
import { formatDate, formatMoney } from '@/lib/format'
import { ApiError } from '@/lib/http'
import { CATEGORY_META, KIND_TEXT } from './categories'
import { AssetIcon, ChangeBadge } from './components/AssetBits'
import { AddValuationDialog, EditAssetDialog } from './components/AssetDialogs'
import { EquityInsightsDialog } from './components/EquityInsightsDialog'
import { useAsset, useDeleteAsset, useDeleteValuation, useValuations } from './hooks'
import { assetCurrentTotal, assetPreviousTotal, formatShares, hasQuantity } from './schema'
import type { Asset, Valuation } from './types'
import { useRequireInvestorProfile } from '@/features/investor-profile/gate'

export function AssetDetailPage() {
  const { assetId = '' } = useParams()
  const { pathname } = useLocation()
  const { data: asset, isPending, isError, error, refetch } = useAsset(assetId)
  // The URL says which list we came from even before the asset loads.
  const kind = asset?.kind ?? (pathname.startsWith('/debts') ? 'liability' : 'asset')
  const text = KIND_TEXT[kind]

  return (
    <>
      <Link
        to={text.listPath}
        className="mb-6 inline-flex items-center gap-1 text-sm font-medium text-slate-500 hover:text-slate-900 dark:text-slate-400 dark:hover:text-white"
      >
        <ChevronLeft className="size-4" /> All {text.plural}
      </Link>

      {isPending ? (
        <PageLoader />
      ) : isError ? (
        <ErrorState
          message={
            error instanceof ApiError && error.status === 404
              ? `This ${text.singular} doesn’t exist or was deleted.`
              : error.message
          }
          onRetry={() => refetch()}
        />
      ) : (
        <AssetDetail asset={asset} />
      )}
    </>
  )
}

function AssetDetail({ asset }: { asset: Asset }) {
  const navigate = useNavigate()
  const valuations = useValuations(asset.id)
  const deleteAsset = useDeleteAsset(asset.id)
  const [dialog, setDialog] = useState<'value' | 'edit' | 'delete' | 'insights' | null>(null)
  const close = () => setDialog(null)
  const guard = useRequireInvestorProfile()
  const text = KIND_TEXT[asset.kind]
  const isAsset = asset.kind === 'asset'
  const isEquity = isAsset && asset.category === 'equity'
  const totalCurrent = assetCurrentTotal(asset)
  const totalPrevious = assetPreviousTotal(asset)

  return (
    <div className="space-y-6">
      {/* Header */}
      <div className="flex flex-wrap items-start justify-between gap-4">
        <div className="flex min-w-0 items-center gap-4">
          <AssetIcon category={asset.category} size="lg" />
          <div className="min-w-0">
            <h1 className="truncate text-2xl font-bold tracking-tight sm:text-3xl">{asset.name}</h1>
            <p className="text-sm text-slate-500 dark:text-slate-400">
              {CATEGORY_META[asset.category].label}
              {hasQuantity(asset.quantity) && <> · {formatShares(asset.quantity)}</>} · {asset.currency}
              {asset.notes && <> · {asset.notes}</>}
            </p>
          </div>
        </div>
        <div className="flex flex-wrap gap-2">
          <Button variant="secondary" className="px-3" onClick={() => guard(() => setDialog('edit'))} aria-label={`Edit ${text.singular}`}>
            <Pencil className="size-4" />
          </Button>
          <Button variant="secondary" className="px-3" onClick={() => setDialog('delete')} aria-label={`Delete ${text.singular}`}>
            <Trash2 className="size-4" />
          </Button>
          {isEquity && (
            <Button variant="secondary" onClick={() => setDialog('insights')}>
              <Sparkles className="size-4" /> Equity insights
            </Button>
          )}
          <Button onClick={() => guard(() => setDialog('value'))}>
            <Plus className="size-4" /> Update {text.valueNoun}
          </Button>
        </div>
      </div>

      {/* Current value + chart */}
      <Card className="p-5 sm:p-6">
        <p className="text-sm font-medium text-slate-500 dark:text-slate-400">
          {isAsset ? (isEquity && hasQuantity(asset.quantity) ? 'Total value' : 'Current value') : 'Current balance'}
        </p>
        <div className="mt-1 flex flex-wrap items-baseline gap-x-3 gap-y-1">
          <p className="text-4xl font-semibold tracking-tight tabular-nums">
            {formatMoney(totalCurrent, asset.currency)}
          </p>
          <ChangeBadge
            current={totalCurrent}
            previous={totalPrevious}
            currency={asset.currency}
            showAmount
            positiveIsGood={isAsset}
          />
        </div>
        <p className="mt-1 text-sm text-slate-500 dark:text-slate-400">
          {isEquity && hasQuantity(asset.quantity) && (
            <>
              {formatShares(asset.quantity)} × {formatMoney(asset.currentValue, asset.currency)}/share ·{' '}
            </>
          )}
          as of {formatDate(asset.currentValueDate)}
        </p>

        <div className="mt-6">
          {valuations.isPending ? (
            <PageLoader />
          ) : valuations.isError ? (
            <Alert>{valuations.error.message}</Alert>
          ) : valuations.data.length < 2 ? (
            <div className="flex h-40 flex-col items-center justify-center rounded-xl border border-dashed border-slate-200 text-center dark:border-slate-800">
              <ChartLine className="size-6 text-slate-300 dark:text-slate-600" />
              <p className="mt-2 text-sm text-slate-500 dark:text-slate-400">
                Add another {text.valueNoun} to see how this {text.singular} changes over time.
              </p>
            </div>
          ) : (
            <LineChart
              points={valuations.data.map((v) => ({
                id: v.id,
                date: v.valuedAt,
                timestamp: v.createdAt,
                value: v.value,
              }))}
              currency={asset.currency}
              label={`${asset.name} ${text.valueNoun} history`}
            />
          )}
        </div>
      </Card>

      {/* History table */}
      {valuations.data && <HistoryTable asset={asset} valuations={valuations.data} />}

      <AddValuationDialog open={dialog === 'value'} onClose={close} asset={asset} />
      {isEquity && (
        <EquityInsightsDialog
          open={dialog === 'insights'}
          onClose={close}
          asset={asset}
        />
      )}
      <EditAssetDialog open={dialog === 'edit'} onClose={close} asset={asset} />
      <ConfirmDialog
        open={dialog === 'delete'}
        onClose={close}
        title={`Delete ${asset.name}?`}
        description={`The ${text.singular} and its entire ${text.valueNoun} history will be permanently removed.`}
        confirmLabel={`Delete ${text.singular}`}
        loading={deleteAsset.isPending}
        error={deleteAsset.error?.message}
        onConfirm={() => deleteAsset.mutate(undefined, { onSuccess: () => navigate(text.listPath, { replace: true }) })}
      />
    </div>
  )
}

function HistoryTable({ asset, valuations }: { asset: Asset; valuations: Valuation[] }) {
  const text = KIND_TEXT[asset.kind]
  const deleteValuation = useDeleteValuation(asset.id)
  const [pending, setPending] = useState<Valuation | null>(null)
  const canDelete = valuations.length > 1

  return (
    <Card className="overflow-hidden">
      <div className="flex items-center justify-between border-b border-slate-100 px-5 py-4 dark:border-slate-800">
        <h2 className="font-semibold">
          {asset.kind === 'asset' ? 'Value history' : 'Balance history'}
        </h2>
        <span className="text-sm text-slate-500 dark:text-slate-400">
          {valuations.length} {valuations.length === 1 ? 'entry' : 'entries'}
        </span>
      </div>
      <div className="relative overflow-x-auto">
        <table className="w-full text-sm">
          <thead>
            <tr className="text-left text-xs font-medium uppercase tracking-wide text-slate-500 dark:text-slate-400">
              <th className="px-5 py-3 font-medium">Date</th>
              <th className="px-5 py-3 text-right font-medium">
                {asset.kind === 'asset' ? 'Value' : 'Balance'}
              </th>
              <th className="px-5 py-3 font-medium">Change</th>
              <th className="hidden px-5 py-3 font-medium sm:table-cell">Note</th>
              <th className="px-5 py-3">
                <span className="sr-only">Actions</span>
              </th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100 dark:divide-slate-800">
            {valuations.map((valuation, index) => {
              const older = valuations[index + 1]
              return (
                <tr key={valuation.id} className="hover:bg-slate-50 dark:hover:bg-slate-800/40">
                  <td className="whitespace-nowrap px-5 py-3">
                    {formatDate(valuation.valuedAt)}
                    {index === 0 && (
                      <span className="ml-2 rounded-full bg-brand-50 px-2 py-0.5 text-xs font-medium text-brand-700 dark:bg-brand-500/15 dark:text-brand-400">
                        Current
                      </span>
                    )}
                  </td>
                  <td className="whitespace-nowrap px-5 py-3 text-right font-medium tabular-nums">
                    {formatMoney(valuation.value, asset.currency)}
                  </td>
                  <td className="whitespace-nowrap px-5 py-3">
                    <ChangeBadge
                      current={valuation.value}
                      previous={older?.value ?? null}
                      currency={asset.currency}
                      positiveIsGood={asset.kind === 'asset'}
                    />
                  </td>
                  <td className="hidden max-w-56 truncate px-5 py-3 text-slate-500 sm:table-cell dark:text-slate-400">
                    {valuation.note ?? '—'}
                  </td>
                  <td className="px-3 py-2 text-right">
                    <button
                      type="button"
                      disabled={!canDelete}
                      onClick={() => {
                        deleteValuation.reset()
                        setPending(valuation)
                      }}
                      title={
                        canDelete
                          ? `Delete this ${text.valueNoun}`
                          : `A ${text.singular} needs at least one ${text.valueNoun}`
                      }
                      aria-label={`Delete ${text.valueNoun} from ${formatDate(valuation.valuedAt)}`}
                      className={cn(
                        'flex size-8 items-center justify-center rounded-lg text-slate-400 transition-colors',
                        'hover:bg-rose-50 hover:text-rose-600 dark:hover:bg-rose-950/40',
                        'disabled:pointer-events-none disabled:opacity-30',
                      )}
                    >
                      <Trash2 className="size-4" />
                    </button>
                  </td>
                </tr>
              )
            })}
          </tbody>
        </table>
      </div>

      <ConfirmDialog
        open={pending !== null}
        onClose={() => setPending(null)}
        title={`Delete this ${text.valueNoun}?`}
        description={
          pending
            ? `${formatMoney(pending.value, asset.currency)} recorded for ${formatDate(pending.valuedAt)} will be removed from the history.`
            : ''
        }
        confirmLabel={`Delete ${text.valueNoun}`}
        loading={deleteValuation.isPending}
        error={deleteValuation.error?.message}
        onConfirm={() =>
          pending && deleteValuation.mutate(pending.id, { onSuccess: () => setPending(null) })
        }
      />
    </Card>
  )
}
