import { ApiError } from '@/lib/http'
import { mockDelay as delay } from '@/lib/mock'
import type { AuthApi } from './api'
import type { User } from './types'

/**
 * In-browser stand-in for the backend's /auth & /account endpoints.
 * Demo credentials: demo@example.com / password123 (invite code: DEMO-INVITE)
 */
const STORAGE_KEY = 'pf.mockSession'
let mockUser: User = {
  id: 'u_demo',
  email: 'demo@example.com',
  name: 'Demo User',
  emailVerified: true,
}
let mockPassword = 'password123'

function readSession(): User | null {
  try {
    const raw = localStorage.getItem(STORAGE_KEY) ?? sessionStorage.getItem(STORAGE_KEY)
    return raw ? (JSON.parse(raw) as User) : null
  } catch {
    return null
  }
}

function clearSession() {
  localStorage.removeItem(STORAGE_KEY)
  sessionStorage.removeItem(STORAGE_KEY)
}

export const mockAuthApi: AuthApi = {
  async config() {
    await delay(100)
    return { registrationMode: 'invite', emailVerificationRequired: false }
  },

  async login({ username, password, rememberMe }) {
    await delay(400)
    if (username.toLowerCase() !== mockUser.email.toLowerCase() || password !== mockPassword) {
      throw new ApiError('Incorrect username or password', 401)
    }
    const storage = rememberMe ? localStorage : sessionStorage
    storage.setItem(STORAGE_KEY, JSON.stringify(mockUser))
    return mockUser
  },

  async register({ email, password, inviteCode, rememberMe }) {
    await delay(400)
    if (!inviteCode || inviteCode.trim().toUpperCase() !== 'DEMO-INVITE') {
      throw new ApiError('Invalid, expired, or already used invite code', 422, 'VALIDATION_FAILED', {
        inviteCode: 'Invalid, expired, or already used invite code',
      })
    }
    mockUser = {
      id: `u_${Date.now()}`,
      email: email.trim().toLowerCase(),
      name: email.split('@')[0] || 'User',
      emailVerified: false,
    }
    mockPassword = password
    const storage = rememberMe ? localStorage : sessionStorage
    storage.setItem(STORAGE_KEY, JSON.stringify(mockUser))
    return { user: mockUser, emailVerificationRequired: false, signedIn: true }
  },

  async verifyEmail(token) {
    await delay(250)
    if (!token.trim()) throw new ApiError('Invalid or expired verification link.', 400)
    mockUser = { ...mockUser, emailVerified: true }
    if (readSession()) localStorage.setItem(STORAGE_KEY, JSON.stringify(mockUser))
  },

  async resendVerification() {
    await delay(250)
  },

  async forgotPassword() {
    await delay(300)
  },

  async resetPassword(token, newPassword) {
    await delay(300)
    if (!token.trim()) throw new ApiError('Invalid or expired reset link.', 400)
    mockPassword = newPassword
    clearSession()
  },

  async changePassword(currentPassword, newPassword) {
    await delay(300)
    if (currentPassword !== mockPassword) {
      throw new ApiError('Some fields are invalid.', 422, 'VALIDATION_FAILED', {
        currentPassword: 'Current password is incorrect',
      })
    }
    mockPassword = newPassword
    clearSession()
  },

  async me() {
    await delay(150)
    return readSession()
  },

  async logout() {
    await delay(150)
    clearSession()
  },

  async logoutAll() {
    await delay(200)
    clearSession()
  },

  async exportAccountData() {
    await delay(300)
    const now = new Date().toISOString()
    return {
      filename: `wanaka-account-export-${now.slice(0, 10)}.json`,
      data: {
        schemaVersion: 1,
        exportedAt: now,
        account: {
          id: mockUser.id,
          username: mockUser.email,
          status: 'enabled',
          emailVerified: mockUser.emailVerified,
          emailVerifiedAt: mockUser.emailVerified ? now : null,
          createdAt: now,
        },
        profile: null,
        preferences: { baseCurrency: 'USD' },
        investorProfile: null,
        assets: [],
        valuations: [],
        expenses: [],
        shopping: { stores: [], products: [], lists: [] },
        nudges: { goal: null, logs: [] },
      },
    }
  },

  async deleteAccount(password) {
    await delay(300)
    if (password !== mockPassword) {
      throw new ApiError('Some fields are invalid.', 422, 'VALIDATION_FAILED', {
        password: 'Password is incorrect',
      })
    }
    clearSession()
  },
}
