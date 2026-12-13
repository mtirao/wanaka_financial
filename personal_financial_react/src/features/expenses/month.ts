import { parseIsoDate, toIsoDate } from '@/lib/format'

/** Calendar-month helpers. A month is identified by 'YYYY-MM'. */

export const monthOf = (isoDate: string) => isoDate.slice(0, 7)

export function addMonths(month: string, delta: number) {
  const date = parseIsoDate(`${month}-01`)
  date.setMonth(date.getMonth() + delta)
  return toIsoDate(date).slice(0, 7)
}

export const firstDay = (month: string) => `${month}-01`

export function daysInMonth(month: string) {
  const [year, m] = month.split('-').map(Number)
  return new Date(year, m, 0).getDate()
}

export const lastDay = (month: string) => `${month}-${String(daysInMonth(month)).padStart(2, '0')}`

export function formatMonth(month: string) {
  return parseIsoDate(`${month}-01`).toLocaleDateString(undefined, { month: 'long', year: 'numeric' })
}
