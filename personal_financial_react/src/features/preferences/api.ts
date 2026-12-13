import { http, request } from '@/lib/http'
import { isMockApi, mockDelay } from '@/lib/mock'

export interface Preferences {
  /** ISO 4217 code every total is converted to. */
  baseCurrency: string
}

export const DEFAULT_PREFERENCES: Preferences = { baseCurrency: 'USD' }

/**
 * Backend contract (wanaka_personal_financial; per user, session cookie; also PATCH):
 *   GET /preferences                 -> 200 Preferences (defaults if never saved)
 *   PUT /preferences   Preferences   -> 200 Preferences
 */
export interface PreferencesApi {
  get(): Promise<Preferences>
  update(preferences: Preferences): Promise<Preferences>
}

const httpPreferencesApi: PreferencesApi = {
  get: () => request(http.get<Preferences>('/preferences')),
  update: (preferences) => request(http.put<Preferences>('/preferences', preferences)),
}

const STORAGE_KEY = 'pf.mock.preferences'

const mockPreferencesApi: PreferencesApi = {
  async get() {
    await mockDelay(150)
    try {
      const raw = localStorage.getItem(STORAGE_KEY)
      if (raw) return { ...DEFAULT_PREFERENCES, ...(JSON.parse(raw) as Partial<Preferences>) }
    } catch {
      // use defaults
    }
    return DEFAULT_PREFERENCES
  },
  async update(preferences) {
    await mockDelay(200)
    localStorage.setItem(STORAGE_KEY, JSON.stringify(preferences))
    return preferences
  },
}

export const preferencesApi: PreferencesApi = isMockApi ? mockPreferencesApi : httpPreferencesApi
