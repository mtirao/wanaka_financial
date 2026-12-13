import { ApiError } from '@/lib/http'
import { mockDelay as delay } from '@/lib/mock'
import type { AuthApi } from './api'
import type { User } from './types'

/**
 * In-browser stand-in for the backend's /auth endpoints, so the UI can be developed without it.
 * Demo credentials: demo@example.com / password123
 */
const STORAGE_KEY = 'pf.mockSession'
const DEMO_USER: User = { id: 'u_demo', email: 'demo@example.com', name: 'Demo User' }
const DEMO_PASSWORD = 'password123'

function readSession(): User | null {
  try {
    const raw = localStorage.getItem(STORAGE_KEY) ?? sessionStorage.getItem(STORAGE_KEY)
    return raw ? (JSON.parse(raw) as User) : null
  } catch {
    return null
  }
}

export const mockAuthApi: AuthApi = {
  async login({ username, password, rememberMe }) {
    await delay(700)
    if (username.toLowerCase() !== DEMO_USER.email || password !== DEMO_PASSWORD) {
      throw new ApiError('Incorrect username or password', 401)
    }
    const storage = rememberMe ? localStorage : sessionStorage
    storage.setItem(STORAGE_KEY, JSON.stringify(DEMO_USER))
    return DEMO_USER
  },

  async me() {
    await delay(150)
    return readSession()
  },

  async logout() {
    await delay(150)
    localStorage.removeItem(STORAGE_KEY)
    sessionStorage.removeItem(STORAGE_KEY)
  },
}
