/// <reference types="vite/client" />

interface ImportMetaEnv {
  readonly VITE_API_BASE_URL?: string
  /** Data features: "true" = in-browser mock, "false" = real backend. Defaults to mock in dev. */
  readonly VITE_USE_MOCK_API?: string
  /** Login/session only: "true" = mock, "false" = real backend. Defaults to VITE_USE_MOCK_API's choice. */
  readonly VITE_USE_MOCK_AUTH?: string
}

interface ImportMeta {
  readonly env: ImportMetaEnv
}
