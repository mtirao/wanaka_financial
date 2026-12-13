/**
 * In-browser mock backend switches, so the UI can be developed without the real backend.
 *
 * - `VITE_USE_MOCK_API` ("true" | "false"): data features (assets, expenses, preferences, fx,
 *   net worth). Unset → mock in dev, real backend in production builds.
 * - `VITE_USE_MOCK_AUTH` ("true" | "false"): login/session only. Unset → follows the data switch.
 *   Set it to "false" to sign in through the real backend while the data features stay mocked.
 */
const parse = (flag: string | undefined) => (flag === 'true' ? true : flag === 'false' ? false : undefined)

export const isMockApi = parse(import.meta.env.VITE_USE_MOCK_API) ?? import.meta.env.DEV

export const isMockAuth = parse(import.meta.env.VITE_USE_MOCK_AUTH) ?? isMockApi

export const mockDelay = (ms = 300) => new Promise((resolve) => setTimeout(resolve, ms))

export const newId = (prefix: string) => `${prefix}_${crypto.randomUUID()}`
