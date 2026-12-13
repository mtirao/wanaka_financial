export interface User {
  id: string
  email: string
  name: string
}

export interface LoginCredentials {
  /** Email or username, as registered in the backend (`user add`). */
  username: string
  password: string
  rememberMe: boolean
}
