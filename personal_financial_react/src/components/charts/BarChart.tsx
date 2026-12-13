import { useState, type KeyboardEvent } from 'react'
import { useElementWidth } from '@/hooks/useElementWidth'
import { formatMoney } from '@/lib/format'
import { niceTicks } from './ticks'

export interface Bar {
  key: string
  /** Short axis label (e.g. day of month). */
  axisLabel: string
  /** Full label for the tooltip (e.g. "Dec 3, 2026"). */
  label: string
  value: number
}

const HEIGHT = 200
const MARGIN = { top: 16, right: 8, bottom: 28, left: 56 }
const RADIUS = 4

/** Rect with only the top corners rounded, anchored to the baseline. */
function barPath(x: number, y: number, width: number, height: number) {
  const r = Math.min(RADIUS, width / 2, height)
  return `M${x},${y + height} V${y + r} Q${x},${y} ${x + r},${y} H${x + width - r} Q${x + width},${y} ${x + width},${y + r} V${y + height} Z`
}

interface BarChartProps {
  bars: Bar[]
  currency: string
  /** Series name, for the accessible label and tooltip. */
  label: string
  /** Show an axis label every N bars (plus the first). */
  labelEvery?: number
}

/**
 * Single-series column chart for non-negative money values (e.g. spending per day).
 * Thin rounded-top bars, recessive grid, full-height hover targets with a tooltip, ←/→ keys.
 * Pair it with a list/table of the same data.
 */
export function BarChart({ bars, currency, label, labelEvery = 7 }: BarChartProps) {
  const [containerRef, width] = useElementWidth<HTMLDivElement>()
  const [active, setActive] = useState<number | null>(null)

  if (bars.length === 0) return null

  const innerWidth = Math.max(width - MARGIN.left - MARGIN.right, 1)
  const innerHeight = HEIGHT - MARGIN.top - MARGIN.bottom
  const baseline = MARGIN.top + innerHeight
  const ticks = niceTicks(0, Math.max(...bars.map((b) => b.value), 0), 3)
  const yMax = ticks[ticks.length - 1]
  const y = (value: number) => baseline - (value / yMax) * innerHeight

  const slot = innerWidth / bars.length
  // 2px surface gap between neighbours, bars never wider than 24px.
  const barWidth = Math.max(Math.min(slot - 2, 24), 1)
  const slotX = (i: number) => MARGIN.left + i * slot

  function handleKeyDown(event: KeyboardEvent<SVGSVGElement>) {
    if (event.key !== 'ArrowLeft' && event.key !== 'ArrowRight') return
    event.preventDefault()
    const step = event.key === 'ArrowLeft' ? -1 : 1
    setActive((i) => Math.min(bars.length - 1, Math.max(0, (i ?? bars.length - 1) + step)))
  }

  const activeBar = active !== null ? bars[active] : null
  const tooltipLeft =
    active !== null ? Math.min(Math.max(slotX(active) + slot / 2, 70), width - 70) : 0

  return (
    <div ref={containerRef} className="relative" style={{ height: HEIGHT }}>
      {width > 0 && (
        <svg
          width={width}
          height={HEIGHT}
          role="img"
          aria-label={`${label}: ${bars.length} bars. Use left and right arrow keys to inspect values.`}
          tabIndex={0}
          className="rounded-lg focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-500"
          onPointerLeave={() => setActive(null)}
          onFocus={() => setActive(bars.length - 1)}
          onBlur={() => setActive(null)}
          onKeyDown={handleKeyDown}
        >
          {ticks.map((tick) => (
            <g key={tick}>
              <line
                x1={MARGIN.left}
                x2={width - MARGIN.right}
                y1={y(tick)}
                y2={y(tick)}
                className={
                  tick === 0
                    ? 'stroke-slate-300 dark:stroke-slate-700'
                    : 'stroke-slate-200 dark:stroke-slate-800'
                }
                strokeWidth={1}
              />
              <text
                x={MARGIN.left - 10}
                y={y(tick)}
                dy="0.32em"
                textAnchor="end"
                className="fill-slate-500 text-[11px] dark:fill-slate-400"
              >
                {formatMoney(tick, currency, { compact: true })}
              </text>
            </g>
          ))}

          {bars.map((bar, i) =>
            i === 0 || (i + 1) % labelEvery === 0 ? (
              <text
                key={bar.key}
                x={slotX(i) + slot / 2}
                y={HEIGHT - 8}
                textAnchor="middle"
                className="fill-slate-500 text-[11px] dark:fill-slate-400"
              >
                {bar.axisLabel}
              </text>
            ) : null,
          )}

          <g className="text-brand-600 dark:text-brand-500">
            {bars.map((bar, i) => {
              const top = y(bar.value)
              const height = baseline - top
              return (
                <g key={bar.key} onPointerEnter={() => setActive(i)}>
                  {/* Hit target: the whole column, bigger than the mark. */}
                  <rect
                    x={slotX(i)}
                    y={MARGIN.top}
                    width={slot}
                    height={innerHeight}
                    className={i === active ? 'fill-slate-500/10' : 'fill-transparent'}
                  />
                  {height > 0 && (
                    <path
                      d={barPath(slotX(i) + (slot - barWidth) / 2, top, barWidth, height)}
                      fill="currentColor"
                      className="pointer-events-none"
                    />
                  )}
                </g>
              )
            })}
          </g>
        </svg>
      )}

      {activeBar && active !== null && (
        <div
          className="pointer-events-none absolute z-10 -translate-x-1/2 -translate-y-full whitespace-nowrap rounded-lg border border-slate-200 bg-white px-3 py-2 text-xs shadow-lg dark:border-slate-700 dark:bg-slate-800"
          style={{ left: tooltipLeft, top: Math.min(y(activeBar.value), baseline - 8) - 8 }}
        >
          <p className="text-slate-500 dark:text-slate-400">{activeBar.label}</p>
          <p className="mt-0.5 flex items-center gap-1.5 font-semibold text-slate-900 dark:text-white">
            <span className="size-2 rounded-sm bg-brand-600 dark:bg-brand-500" aria-hidden />
            <span className="sr-only">{label}:</span>
            {formatMoney(activeBar.value, currency)}
          </p>
        </div>
      )}
    </div>
  )
}
