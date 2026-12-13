import type { InvestorProfile } from './types'

/**
 * The investor profile is required: until the user has one, assessed within the last year,
 * the backend refuses to record new information (creating or editing assets, debts, values and
 * expenses) with 403 and one of these codes. Reads, deletes, the personal profile, preferences
 * and the assessment itself are never blocked. Backend: `InvestorProfilePolicy`.
 */
export const INVESTOR_PROFILE_REQUIRED = 'INVESTOR_PROFILE_REQUIRED'
export const INVESTOR_PROFILE_EXPIRED = 'INVESTOR_PROFILE_EXPIRED'

export const isInvestorProfileGateCode = (code: string | undefined) =>
  code === INVESTOR_PROFILE_REQUIRED || code === INVESTOR_PROFILE_EXPIRED

/** Days before `reviewDueAt` from which the UI reminds the user to retake the assessment. */
export const REVIEW_REMINDER_DAYS = 30

/**
 * - `loading` / `unknown`: not known yet, or it failed to load (the backend still enforces the rule)
 * - `missing`: never assessed
 * - `expired`: last assessment a year old or more
 * - `due-soon`: still valid, but expires within REVIEW_REMINDER_DAYS
 * - `current`: valid
 */
export type InvestorProfileStanding = 'loading' | 'unknown' | 'missing' | 'expired' | 'due-soon' | 'current'

/** One calendar year after the last assessment (same as the backend; 29 Feb → 28 Feb). */
export function reviewDueAt(updatedAt: string): string {
  const due = new Date(updatedAt)
  const month = due.getUTCMonth()
  due.setUTCFullYear(due.getUTCFullYear() + 1)
  if (due.getUTCMonth() !== month) due.setUTCDate(0) // rolled over into March
  return due.toISOString()
}

export function standingOf(
  profile: InvestorProfile | null | undefined,
  now: Date = new Date(),
): Exclude<InvestorProfileStanding, 'loading' | 'unknown'> {
  if (!profile) return 'missing'
  const due = new Date(profile.reviewDueAt).getTime()
  // the server's flag wins; the date check also catches a page left open past the due date
  if (profile.reviewRequired || now.getTime() >= due) return 'expired'
  if (due - now.getTime() <= REVIEW_REMINDER_DAYS * 86_400_000) return 'due-soon'
  return 'current'
}

/** Whether new information can be recorded. */
export const canRecord = (standing: InvestorProfileStanding) => standing !== 'missing' && standing !== 'expired'

export function formatReviewDate(iso: string) {
  return new Date(iso).toLocaleDateString(undefined, { dateStyle: 'medium' })
}
