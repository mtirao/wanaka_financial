import { ApiError, http, toApiError } from '@/lib/http'
import { isMockAuth } from '@/lib/mock'
import { mockAuthApi } from './mockApi'
import type { LoginCredentials, User } from './types'

/**
 * Backend contract (wanaka_personal_financial, httpOnly `wanaka_session` cookie; the
 * browser never sees a token):
 *   POST /auth/login   { username, password, rememberMe } -> 200 { user } + cookie
 *                      | 401 INVALID_CREDENTIALS | 403 ACCOUNT_DISABLED
 *                      rememberMe: persistent cookie (30 days); otherwise a browser-session cookie
 *   GET  /auth/me      -> 200 { user } | 401 UNAUTHORIZED
 *   POST /auth/logout  -> 200 { ok: true } (ends the session, clears the cookie)
 *
 * `user` is `{ id, username }`; the username is what was registered (an email or a plain name).
 */
export interface AuthApi {
  login(credentials: LoginCredentials): Promise<User>
  me(): Promise<User | null>
  logout(): Promise<void>
}

/** User as returned by the backend; fields are optional so older/partial shapes still map. */
interface ApiUser {
  id?: string
  sub?: string
  username?: string
  email?: string
  name?: string
}

/** Maps the backend's user onto the app's `User`, filling the gaps from the sign-in name. */
export function toUser(raw: ApiUser): User {
  const username = raw.username ?? raw.email ?? ''
  const isEmail = username.includes('@')
  return {
    id: raw.id ?? raw.sub ?? username,
    email: raw.email ?? (isEmail ? username : ''),
    name: raw.name || (isEmail ? username.split('@')[0] : username) || 'User',
  }
}

const httpAuthApi: AuthApi = {
  async login(credentials) {
    try {
      const { data } = await http.post<{ user: ApiUser }>('/auth/login', credentials)
      return toUser(data.user)
    } catch (error) {
      const apiError = toApiError(error)
      if (apiError.status === 401) throw new ApiError('Incorrect username or password', 401)
      if (apiError.status === undefined || apiError.status >= 500) {
        throw new ApiError(
          'The sign-in service is unavailable right now. Please try again in a moment.',
          apiError.status,
        )
      }
      throw apiError
    }
  },

  async me() {
    try {
      const { data } = await http.get<{ user: ApiUser }>('/auth/me')
      return toUser(data.user)
    } catch (error) {
      const apiError = toApiError(error)
      if (apiError.status === 401) return null
      throw apiError
    }
  },

  async logout() {
    await http.post('/auth/logout')
  },
}

export const authApi: AuthApi = isMockAuth ? mockAuthApi : httpAuthApi
