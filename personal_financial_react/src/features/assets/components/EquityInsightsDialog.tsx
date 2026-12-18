import { Check, Info, RefreshCw, Sparkles, TrendingDown, TrendingUp, Minus } from 'lucide-react'
import { useState } from 'react'
import { Alert } from '@/components/ui/Alert'
import { Button } from '@/components/ui/Button'
import { Dialog, DialogActions } from '@/components/ui/Dialog'
import { PageLoader } from '@/components/ui/PageStates'
import { useRequireInvestorProfile } from '@/features/investor-profile/gate'
import { cn } from '@/lib/cn'
import { formatMoney, todayIso } from '@/lib/format'
import { ChangeBadge } from './AssetBits'
import { useAddValuation, useEquityInsight } from '../hooks'
import { formatShares, hasQuantity } from '../schema'
import type { Asset, EquityInsight, EquitySignal } from '../types'

interface Props {
  open: boolean
  onClose: () => void
  asset: Asset
}

function roundToTwoDecimals(value: number): number {
  return Math.round((value + Number.EPSILON) * 100) / 100
}

function formatVolume(value: number): string {
  return new Intl.NumberFormat(undefined, {
    notation: 'compact',
    maximumFractionDigits: 1,
  }).format(value)
}

const SIGNAL_STYLES: Record<EquitySignal, { badge: string; label: string }> = {
  BUY: {
    badge:
      'bg-emerald-50 text-emerald-700 ring-1 ring-inset ring-emerald-600/20 dark:bg-emerald-500/15 dark:text-emerald-300 dark:ring-emerald-500/30',
    label: 'BUY',
  },
  HOLD: {
    badge:
      'bg-amber-50 text-amber-700 ring-1 ring-inset ring-amber-600/20 dark:bg-amber-500/15 dark:text-amber-300 dark:ring-amber-500/30',
    label: 'HOLD',
  },
  SELL: {
    badge:
      'bg-rose-50 text-rose-700 ring-1 ring-inset ring-rose-600/20 dark:bg-rose-500/15 dark:text-rose-300 dark:ring-rose-500/30',
    label: 'SELL',
  },
}

export function EquityInsightsDialog({ open, onClose, asset }: Props) {
  return (
    <Dialog
      open={open}
      onClose={onClose}
      size="lg"
      title={`${asset.name.trim().toUpperCase()} insights`}
      description="Live technical indicators, AI narrative, and one-click valuation update."
    >
      <EquityInsightsBody asset={asset} onClose={onClose} />
    </Dialog>
  )
}

function EquityInsightsBody({
  asset,
  onClose,
}: {
  asset: Asset
  onClose: () => void
}) {
  const insight = useEquityInsight(asset.name, { ai: true, enabled: true })
  const addValuation = useAddValuation(asset.id)
  const guard = useRequireInvestorProfile()
  const [savedToday, setSavedToday] = useState(false)

  const saving = addValuation.isPending
  const saveError = addValuation.error?.message

  const handleUpdateValue = (data: EquityInsight) => {
    const roundedClose = roundToTwoDecimals(data.indicators.close)
    const input = {
      value: roundedClose,
      valuedAt: todayIso(),
      note: `Market close (${data.ticker} · ${data.signal})`,
    }

    guard(() => {
      addValuation.reset()
      setSavedToday(false)
      addValuation.mutate(input, { onSuccess: () => setSavedToday(true) })
    })
  }

  if (insight.isPending) {
    return (
      <div className="space-y-2 py-6 text-center">
        <PageLoader />
        <p className="text-sm text-slate-500 dark:text-slate-400">
          Fetching market data &amp; AI analysis for {asset.name.trim().toUpperCase()}…
        </p>
      </div>
    )
  }

  if (insight.isError) {
    return (
      <div className="space-y-4">
        <Alert>{insight.error.message}</Alert>
        <DialogActions>
          <Button variant="secondary" onClick={onClose}>
            Close
          </Button>
          <Button onClick={() => insight.refetch()}>
            <RefreshCw className="size-4" /> Try again
          </Button>
        </DialogActions>
      </div>
    )
  }

  const data = insight.data
  const ind = data.indicators
  const roundedClose = roundToTwoDecimals(ind.close)
  const positionTotal =
    hasQuantity(asset.quantity) ? roundToTwoDecimals(roundedClose * asset.quantity) : null
  const signalMeta = SIGNAL_STYLES[data.signal]
  const scoreText = data.score > 0 ? `+${data.score}` : `${data.score}`
  const SignalIcon =
    data.signal === 'BUY' ? TrendingUp : data.signal === 'SELL' ? TrendingDown : Minus

  return (
    <div className="space-y-5">
      {/* Signal & price hero */}
      <div className="rounded-xl border border-slate-200/80 bg-slate-50/70 p-4 dark:border-slate-800 dark:bg-slate-800/40">
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div>
            <p className="text-xs font-medium uppercase tracking-wide text-slate-500 dark:text-slate-400">
              Latest market close (per share)
            </p>
            <div className="mt-1 flex flex-wrap items-baseline gap-2.5">
              <p className="text-3xl font-semibold tracking-tight tabular-nums">
                {formatMoney(roundedClose, asset.currency)}
              </p>
              <ChangeBadge
                current={roundedClose}
                previous={asset.currentValue}
                currency={asset.currency}
                showAmount
                positiveIsGood
              />
            </div>
            <p className="mt-1 text-xs text-slate-500 dark:text-slate-400">
              {positionTotal !== null && hasQuantity(asset.quantity) ? (
                <>
                  Position total ({formatShares(asset.quantity)}):{' '}
                  <strong className="font-semibold text-slate-700 dark:text-slate-200">
                    {formatMoney(positionTotal, asset.currency)}
                  </strong>{' '}
                  · Stored: {formatMoney(asset.currentValue, asset.currency)}/share
                </>
              ) : (
                <>Current stored value: {formatMoney(asset.currentValue, asset.currency)}</>
              )}
            </p>
          </div>
          <div className="flex flex-col items-end gap-1">
            <span
              className={cn(
                'inline-flex items-center gap-1.5 rounded-full px-3 py-1 text-xs font-semibold',
                signalMeta.badge,
              )}
            >
              <SignalIcon className="size-3.5" />
              {signalMeta.label} · {scoreText}
            </span>
            <span className="text-xs text-slate-500 dark:text-slate-400">Composite score</span>
          </div>
        </div>
      </div>

      {/* AI narrative */}
      {data.aiSummary ? (
        <div className="rounded-xl border border-brand-200/70 bg-brand-50/50 p-4 dark:border-brand-500/20 dark:bg-brand-500/10">
          <div className="mb-1.5 flex items-center gap-1.5 text-xs font-semibold uppercase tracking-wide text-brand-700 dark:text-brand-300">
            <Sparkles className="size-3.5" /> AI Summary
          </div>
          <p className="text-sm leading-relaxed text-slate-700 dark:text-slate-200">
            {data.aiSummary}
          </p>
        </div>
      ) : (
        data.aiNote && (
          <p className="rounded-lg bg-slate-100 px-3 py-2 text-xs text-slate-600 dark:bg-slate-800/70 dark:text-slate-400">
            {data.aiNote}
          </p>
        )
      )}

      {/* Technical indicators grid */}
      <div>
        <h3 className="mb-2 text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
          Technical indicators
        </h3>
        <div className="grid grid-cols-2 gap-2.5 sm:grid-cols-3">
          <MetricTile label="RSI (14)" value={ind.rsi !== null ? ind.rsi.toFixed(1) : '—'} />
          <MetricTile
            label="MACD histogram"
            value={
              ind.macdHistogram !== null
                ? `${ind.macdHistogram > 0 ? '+' : ''}${ind.macdHistogram.toFixed(4)}`
                : '—'
            }
          />
          <MetricTile
            label="Bollinger %B"
            value={ind.bbPctB !== null ? ind.bbPctB.toFixed(2) : '—'}
            hint={
              ind.bbLower !== null && ind.bbUpper !== null
                ? `${formatMoney(roundToTwoDecimals(ind.bbLower), asset.currency)} – ${formatMoney(roundToTwoDecimals(ind.bbUpper), asset.currency)}`
                : undefined
            }
          />
          <MetricTile
            label="SMA-50"
            value={
              ind.sma50 !== null
                ? formatMoney(roundToTwoDecimals(ind.sma50), asset.currency)
                : '—'
            }
          />
          <MetricTile
            label="SMA-200"
            value={
              ind.sma200 !== null
                ? formatMoney(roundToTwoDecimals(ind.sma200), asset.currency)
                : '—'
            }
          />
          <MetricTile
            label="Volume"
            value={formatVolume(ind.volume)}
            hint={
              ind.volumeAvg20d !== null
                ? `Avg ${formatVolume(ind.volumeAvg20d)}${ind.volumeSpike ? ' · Spike' : ''}`
                : undefined
            }
          />
        </div>
      </div>

      {/* Reasons */}
      {data.reasons.length > 0 && (
        <div>
          <h3 className="mb-2 text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
            Signal drivers
          </h3>
          <ul className="space-y-1.5 text-sm text-slate-600 dark:text-slate-300">
            {data.reasons.map((reason) => (
              <li key={reason} className="flex items-start gap-2">
                <span className="mt-1.5 size-1.5 shrink-0 rounded-full bg-brand-500" />
                <span>{reason}</span>
              </li>
            ))}
          </ul>
        </div>
      )}

      {saveError && <Alert>{saveError}</Alert>}

      {savedToday && (
        <div className="flex items-center gap-2 rounded-xl border border-emerald-200 bg-emerald-50 px-3.5 py-2.5 text-sm font-medium text-emerald-700 dark:border-emerald-500/30 dark:bg-emerald-500/15 dark:text-emerald-300">
          <Check className="size-4 shrink-0" />
          Updated {asset.name} share value to {formatMoney(roundedClose, asset.currency)} for today.
        </div>
      )}

      <p className="flex items-start gap-1.5 text-xs text-slate-500 dark:text-slate-400">
        <Info className="mt-0.5 size-3.5 shrink-0" aria-hidden />
        Technical indicators, signals, and AI summaries are for informational purposes only and do
        not constitute financial, investment, or tax advice.
      </p>

      <DialogActions>
        <Button
          variant="secondary"
          onClick={() => insight.refetch()}
          disabled={insight.isFetching || saving}
        >
          <RefreshCw className={cn('size-4', insight.isFetching && 'animate-spin')} /> Refresh
        </Button>
        <Button
          onClick={() => handleUpdateValue(data)}
          loading={saving}
        >
          Update value to {formatMoney(roundedClose, asset.currency)}
        </Button>
      </DialogActions>
    </div>
  )
}

function MetricTile({ label, value, hint }: { label: string; value: string; hint?: string }) {
  return (
    <div className="rounded-lg border border-slate-200/80 px-3 py-2.5 dark:border-slate-800">
      <p className="text-xs text-slate-500 dark:text-slate-400">{label}</p>
      <p className="mt-0.5 text-sm font-semibold tabular-nums">{value}</p>
      {hint && <p className="mt-0.5 truncate text-[11px] text-slate-400 dark:text-slate-500">{hint}</p>}
    </div>
  )
}
