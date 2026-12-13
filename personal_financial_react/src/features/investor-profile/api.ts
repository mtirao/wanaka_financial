import { ApiError, http, request } from '@/lib/http'
import { isMockApi, mockDelay } from '@/lib/mock'
import { loadMockProfile, saveMockProfile } from './mockStore'
import { reviewDueAt } from './policy'
import { evaluate } from './scoring'
import type { AssessmentInput, InvestorProfile } from './types'

/**
 * Backend contract (wanaka_personal_financial; session cookie, 401 when missing). One investor
 * profile per user; each assessment is scored by the server and replaces it.
 *   GET /investor-profile                    -> 200 InvestorProfile | 404 INVESTOR_PROFILE_NOT_FOUND
 *                                               (+ reviewDueAt = updatedAt + 1 year, reviewRequired once it has passed)
 *   PUT /investor-profile  AssessmentInput   -> 200 InvestorProfile (created or replaced)
 *                                             | 422 VALIDATION_FAILED (fields like "capacity.timeHorizonYears")
 *                                             | 400 INVALID_REQUEST_BODY (unknown enum value, missing field)
 * Limits: timeHorizonYears 1–60, emergencyFundMonths 0–120, investableAmount > 0,
 * monthlyContribution ≥ 0 (both ≤ 2 decimals), currency 3 letters, maxAcceptableLossPct 0–100.
 *
 * The profile is required (see policy.ts): without one assessed in the last year, creating or
 * editing assets, debts, valuations and expenses fails with 403 INVESTOR_PROFILE_REQUIRED |
 * INVESTOR_PROFILE_EXPIRED (errorDetails { reviewDueAt }). The mock enforces the same rule.
 */
export interface InvestorProfileApi {
  /** The user's profile, or null before the first assessment. */
  get(): Promise<InvestorProfile | null>
  assess(input: AssessmentInput): Promise<InvestorProfile>
}

const httpInvestorProfileApi: InvestorProfileApi = {
  async get() {
    try {
      return await request(http.get<InvestorProfile>('/investor-profile'))
    } catch (error) {
      if (error instanceof ApiError && error.status === 404) return null
      throw error
    }
  },
  assess: (input) => request(http.put<InvestorProfile>('/investor-profile', input)),
}

const mockInvestorProfileApi: InvestorProfileApi = {
  async get() {
    await mockDelay(250)
    return loadMockProfile()
  },
  async assess(input) {
    await mockDelay(500)
    const now = new Date().toISOString()
    const profile: InvestorProfile = {
      ...input,
      ...evaluate(input.capacity, input.tolerance),
      createdAt: loadMockProfile()?.createdAt ?? now,
      updatedAt: now,
      reviewDueAt: reviewDueAt(now),
      reviewRequired: false,
    }
    saveMockProfile(profile)
    return profile
  },
}

export const investorProfileApi: InvestorProfileApi = isMockApi
  ? mockInvestorProfileApi
  : httpInvestorProfileApi
