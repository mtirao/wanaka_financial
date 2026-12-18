export type RegistrationMode = 'invite' | 'open' | 'closed'

export interface AuthConfig {
  registrationMode: RegistrationMode
  emailVerificationRequired: boolean
}

export interface User {
  id: string
  email: string
  name: string
  emailVerified: boolean
}

export interface LoginCredentials {
  /** Email or username, as registered in the backend. */
  username: string
  password: string
  rememberMe: boolean
}

export interface RegisterInput {
  email: string
  password: string
  inviteCode?: string
  rememberMe: boolean
}

export interface RegisterResult {
  user: User
  emailVerificationRequired: boolean
  signedIn: boolean
}
