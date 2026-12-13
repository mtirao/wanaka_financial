const formatters = new Map<string, Intl.NumberFormat>()

function getFormatter(key: string, options: Intl.NumberFormatOptions) {
  let formatter = formatters.get(key)
  if (!formatter) {
    formatter = new Intl.NumberFormat(undefined, options)
    formatters.set(key, formatter)
  }
  return formatter
}

interface MoneyOptions {
  /** Short form for tight spaces such as axis labels: $1.2M */
  compact?: boolean
  /** Always show the sign, for deltas: +$120.00 / −$80.00 */
  signed?: boolean
}

export function formatMoney(value: number, currency: string, { compact, signed }: MoneyOptions = {}) {
  return getFormatter(`money|${currency}|${compact}|${signed}`, {
    style: 'currency',
    currency,
    ...(compact && { notation: 'compact', maximumFractionDigits: 1 }),
    ...(signed && { signDisplay: 'exceptZero' }),
  }).format(value)
}

export function formatPercent(ratio: number) {
  return getFormatter('percent', {
    style: 'percent',
    maximumFractionDigits: 1,
    signDisplay: 'exceptZero',
  }).format(ratio)
}

/** Parses a calendar date (YYYY-MM-DD) as local time, avoiding UTC day shifts. */
export function parseIsoDate(iso: string) {
  const [year, month, day] = iso.split('-').map(Number)
  return new Date(year, month - 1, day)
}

export function formatDate(iso: string) {
  return parseIsoDate(iso).toLocaleDateString(undefined, {
    year: 'numeric',
    month: 'short',
    day: 'numeric',
  })
}

/** A Date as a local calendar date (YYYY-MM-DD). */
export function toIsoDate(date: Date) {
  const month = String(date.getMonth() + 1).padStart(2, '0')
  const day = String(date.getDate()).padStart(2, '0')
  return `${date.getFullYear()}-${month}-${day}`
}

/** Today's local date as YYYY-MM-DD. */
export function todayIso() {
  return toIsoDate(new Date())
}

/** The local date `months` months before today, as YYYY-MM-DD. */
export function monthsAgoIso(months: number) {
  const date = new Date()
  date.setMonth(date.getMonth() - months)
  return toIsoDate(date)
}
