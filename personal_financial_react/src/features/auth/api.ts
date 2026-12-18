import { ApiError, http, toApiError } from '@/lib/http'
import { isMockAuth } from '@/lib/mock'
import { mockAuthApi } from './mockApi'
import type { AuthConfig, LoginCredentials, RegisterInput, RegisterResult, User } from './types'

/**
 * Backend contract (wanaka_personal_financial, httpOnly `wanaka_session` cookie; the
 * browser never sees a token):
 *   GET    /auth/config                -> 200 { registrationMode, emailVerificationRequired }
 *   POST   /auth/login                 { username, password, rememberMe } -> 200 { user } + cookie
 *                                      | 401 INVALID_CREDENTIALS | 403 ACCOUNT_DISABLED | 403 EMAIL_NOT_VERIFIED
 *   POST   /auth/register              { email, password, inviteCode?, rememberMe? } -> 201 RegisterResult (+ optional cookie)
 *   POST   /auth/verify-email          { token } -> 200 { ok: true }
 *   POST   /auth/resend-verification   -> 200 { ok: true }
 *   POST   /auth/forgot-password       { email } -> 200 { ok: true }
 *   POST   /auth/reset-password        { token, newPassword } -> 200 { ok: true }
 *   POST   /auth/change-password       { currentPassword, newPassword } -> 200 { ok: true } (revokes all sessions)
 *   GET    /auth/me                    -> 200 { user } | 401 UNAUTHORIZED
 *   POST   /auth/logout                -> 200 { ok: true } (ends current session, clears cookie)
 *   POST   /auth/logout-all            -> 200 { ok: true } (revokes all sessions for user)
 *   GET    /account/export             -> 200 AccountExportDTO (portable JSON archive)
 *   POST   /account/delete-confirmation { password } -> 200 { confirmationToken, expiresAt }
 *   DELETE /account                    Header: X-Delete-Confirmation -> 200 { ok: true }
 */
export interface AccountExportDownload {
  data: unknown
  filename: string
}

export interface AuthApi {
  config(): Promise<AuthConfig>
  login(credentials: LoginCredentials): Promise<User>
  register(input: RegisterInput): Promise<RegisterResult>
  verifyEmail(token: string): Promise<void>
  resendVerification(): Promise<void>
  forgotPassword(email: string): Promise<void>
  resetPassword(token: string, newPassword: string): Promise<void>
  changePassword(currentPassword: string, newPassword: string): Promise<void>
  me(): Promise<User | null>
  logout(): Promise<void>
  logoutAll(): Promise<void>
  exportAccountData(): Promise<AccountExportDownload>
  deleteAccount(password: string): Promise<void>
}

interface ApiUser {
  id?: string
  sub?: string
  username?: string
  email?: string
  name?: string
  emailVerified?: boolean
}

export function toUser(raw: ApiUser): User {
  const username = raw.username ?? raw.email ?? ''
  const isEmail = username.includes('@')
  return {
    id: raw.id ?? raw.sub ?? username,
    email: raw.email ?? (isEmail ? username : ''),
    name: raw.name || (isEmail ? username.split('@')[0] : username) || 'User',
    emailVerified: raw.emailVerified ?? true,
  }
}

const httpAuthApi: AuthApi = {
  async config() {
    try {
      const { data } = await http.get<AuthConfig>('/auth/config')
      return data
    } catch (error) {
      throw toApiError(error)
    }
  },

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

  async register(input) {
    try {
      const payload = {
        email: input.email,
        password: input.password,
        inviteCode: input.inviteCode?.trim() || undefined,
        rememberMe: input.rememberMe,
      }
      const { data } = await http.post<{
        user: ApiUser
        emailVerificationRequired: boolean
        signedIn: boolean
      }>('/auth/register', payload)
      return {
        user: toUser(data.user),
        emailVerificationRequired: data.emailVerificationRequired,
        signedIn: data.signedIn,
      }
    } catch (error) {
      throw toApiError(error)
    }
  },

  async verifyEmail(token) {
    try {
      await http.post('/auth/verify-email', { token })
    } catch (error) {
      throw toApiError(error)
    }
  },

  async resendVerification() {
    try {
      await http.post('/auth/resend-verification')
    } catch (error) {
      throw toApiError(error)
    }
  },

  async forgotPassword(email) {
    try {
      await http.post('/auth/forgot-password', { email })
    } catch (error) {
      throw toApiError(error)
    }
  },

  async resetPassword(token, newPassword) {
    try {
      await http.post('/auth/reset-password', { token, newPassword })
    } catch (error) {
      throw toApiError(error)
    }
  },

  async changePassword(currentPassword, newPassword) {
    try {
      await http.post('/auth/change-password', { currentPassword, newPassword })
    } catch (error) {
      throw toApiError(error)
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

  async logoutAll() {
    try {
      await http.post('/auth/logout-all')
    } catch (error) {
      throw toApiError(error)
    }
  },

  async exportAccountData() {
    try {
      const response = await http.get<unknown>('/account/export')
      const disposition = String(response.headers['content-disposition'] ?? '')
      const match = disposition.match(/filename="?([^";]+)"?/i)
      const fallbackDate = new Date().toISOString().slice(0, 10)
      const filename = match?.[1] || `wanaka-account-export-${fallbackDate}.json`
      return { data: response.data, filename }
    } catch (error) {
      throw toApiError(error)
    }
  },

  async deleteAccount(password) {
    try {
      const { data } = await http.post<{ confirmationToken: string }>('/account/delete-confirmation', {
        password,
      })
      await http.delete('/account', {
        headers: { 'X-Delete-Confirmation': data.confirmationToken },
      })
    } catch (error) {
      throw toApiError(error)
    }
  },
}

export const authApi: AuthApi = isMockAuth ? mockAuthApi : httpAuthApi
