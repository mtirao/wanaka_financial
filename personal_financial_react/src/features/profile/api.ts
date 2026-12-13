import { ApiError, http, request } from '@/lib/http'
import { isMockAuth, mockDelay } from '@/lib/mock'
import type { Profile } from './types'

/**
 * Backend contract (wanaka_personal_financial; cookie session). One profile per signed-in
 * user; empty strings mean "not set".
 *   GET  /profile         -> 200 Profile | 404 PROFILE_NOT_FOUND (no profile yet)
 *   POST /profile Profile -> 204 (created) | 409 PROFILE_ALREADY_EXISTS | 400 INVALID_REQUEST_BODY
 *   PUT  /profile Profile -> 204 (updated) | 404 PROFILE_NOT_FOUND     | 400 INVALID_REQUEST_BODY
 *   POST/PUT: 422 VALIDATION_FAILED (a field over 200 characters)
 *   all: 401 UNAUTHORIZED (no session, or it expired)
 * Every field is required; unset ones are sent as "".
 */
export interface ProfileApi {
  /** The signed-in user's profile, or null when they have none yet. */
  me(): Promise<Profile | null>
  create(profile: Profile): Promise<void>
  update(profile: Profile): Promise<void>
}

const httpProfileApi: ProfileApi = {
  async me() {
    try {
      return await request(http.get<Profile>('/profile'))
    } catch (error) {
      if (error instanceof ApiError && error.status === 404) return null
      throw error
    }
  },
  create: (profile) => request(http.post<void>('/profile', profile)),
  update: (profile) => request(http.put<void>('/profile', profile)),
}

/** Follows the auth switch (the real profile needs the real session). Starts with no profile. */
const STORAGE_KEY = 'pf.mock.profile'

function loadMock(): Profile | null {
  try {
    const raw = localStorage.getItem(STORAGE_KEY)
    return raw ? (JSON.parse(raw) as Profile) : null
  } catch {
    return null
  }
}

const mockProfileApi: ProfileApi = {
  async me() {
    await mockDelay(200)
    return loadMock()
  },
  async create(profile) {
    await mockDelay(400)
    if (loadMock()) throw new ApiError('A profile already exists for this user.', 409)
    localStorage.setItem(STORAGE_KEY, JSON.stringify(profile))
  },
  async update(profile) {
    await mockDelay(400)
    if (!loadMock()) throw new ApiError('No profile exists for this user.', 404)
    localStorage.setItem(STORAGE_KEY, JSON.stringify(profile))
  },
}

export const profileApi: ProfileApi = isMockAuth ? mockProfileApi : httpProfileApi
