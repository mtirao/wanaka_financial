import axios, { AxiosError, type AxiosResponse } from 'axios'

/**
 * Shared HTTP client for talking to the backend (wanaka_personal_financial).
 * Auth is cookie-based (httpOnly session cookie set at sign-in), so we only
 * need `withCredentials` — the frontend never stores tokens.
 */
export const http = axios.create({
  baseURL: import.meta.env.VITE_API_BASE_URL ?? '/api',
  withCredentials: true,
  headers: { 'Content-Type': 'application/json' },
})

export class ApiError extends Error {
  readonly status: number | undefined
  /** The backend's `errorCode` (e.g. `INVESTOR_PROFILE_REQUIRED`), when it sent one. */
  readonly code: string | undefined
  /** Field-level validation messages when the backend returns `VALIDATION_FAILED`. */
  readonly fields: Record<string, string> | undefined

  constructor(message: string, status?: number, code?: string, fields?: Record<string, string>) {
    super(message)
    this.name = 'ApiError'
    this.status = status
    this.code = code
    this.fields = fields
  }
}

export function toApiError(error: unknown): ApiError {
  if (error instanceof ApiError) return error
  if (error instanceof AxiosError) {
    // Backend errors are { errorCode, errorMessage, errorDetails } — 422 VALIDATION_FAILED lists
    // a message per field. `message` is still read for other servers (e.g. a proxy).
    const data = error.response?.data as
      | {
          message?: string
          errorCode?: string
          errorMessage?: string
          errorDetails?: { fields?: Record<string, string> } | null
        }
      | undefined
    const fields = data?.errorDetails?.fields
    const fieldText = fields
      ? Object.entries(fields)
          .map(([field, problem]) => `${field}: ${problem}`)
          .join('; ')
      : ''
    const message = data?.message ?? data?.errorMessage ?? error.message
    return new ApiError(
      fieldText ? `${message} ${fieldText}` : message,
      error.response?.status,
      data?.errorCode,
      fields,
    )
  }
  return new ApiError(error instanceof Error ? error.message : 'Unexpected error')
}

/** Awaits an axios call and returns its body, normalizing failures to ApiError. */
export async function request<T>(call: Promise<AxiosResponse<T>>): Promise<T> {
  try {
    return (await call).data
  } catch (error) {
    throw toApiError(error)
  }
}
