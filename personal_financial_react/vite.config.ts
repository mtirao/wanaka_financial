import { fileURLToPath, URL } from 'node:url'
import tailwindcss from '@tailwindcss/vite'
import react from '@vitejs/plugin-react'
import { defineConfig, loadEnv } from 'vite'

// https://vite.dev/config/
export default defineConfig(({ mode }) => {
  const env = loadEnv(mode, process.cwd(), '')

  return {
    plugins: [react(), tailwindcss()],
    resolve: {
      alias: {
        '@': fileURLToPath(new URL('./src', import.meta.url)),
      },
    },
    server: {
      // Requests to /api are forwarded to the backend so the session cookie
      // stays same-origin during development.
      proxy: {
        '/api': {
          // BACKEND_URL; BFF_URL is still read so older .env.local files keep working
          target: env.BACKEND_URL || env.BFF_URL || 'http://localhost:4000', // wanaka_personal_financial
          changeOrigin: true,
        },
      },
    },
  }
})
