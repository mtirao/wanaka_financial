import { ApiError } from '@/lib/http'
import { INVESTOR_PROFILE_EXPIRED, INVESTOR_PROFILE_REQUIRED, reviewDueAt } from './policy'
import type { InvestorProfile } from './types'

/** The mock backend's investor profile, in localStorage (not per user). */
const STORAGE_KEY = 'pf.mock.investorProfile'

type StoredProfile = Omit<InvestorProfile, 'reviewDueAt' | 'reviewRequired'>

export function loadMockProfile(): InvestorProfile | null {
  try {
    const raw = localStorage.getItem(STORAGE_KEY)
    if (!raw) return null
    const stored = JSON.parse(raw) as StoredProfile
    const due = reviewDueAt(stored.updatedAt)
    return { ...stored, reviewDueAt: due, reviewRequired: Date.now() >= new Date(due).getTime() }
  } catch {
    return null
  }
}

export function saveMockProfile(profile: InvestorProfile) {
  const { reviewDueAt: _due, reviewRequired: _required, ...stored } = profile
  localStorage.setItem(STORAGE_KEY, JSON.stringify(stored))
}

/** The mock's copy of the backend gate: call it first in every mock write that records information. */
export function requireCurrentMockProfile() {
  const profile = loadMockProfile()
  if (!profile)
    throw new ApiError('Complete your investor profile before adding information.', 403, INVESTOR_PROFILE_REQUIRED)
  if (profile.reviewRequired)
    throw new ApiError(
      'Your investor profile is more than a year old: review it before adding information.',
      403,
      INVESTOR_PROFILE_EXPIRED,
    )
}
