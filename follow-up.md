 1. Security & Cost-Protection Blockers (Must-Have Before Opening)
  • Rate limiting & brute-force protection
      • Add IP + account rate limiting on POST /api/auth/login (and future register/reset endpoints) to prevent
      credential stuffing.
      • Important — per-user quota on ?ai=true equity insights: Right now any signed-in user can call GET
      /api/equities/analyze/{anyTicker}?ai=true repeatedly and burn your ANTHROPIC_API_KEY budget or get your server
      IP rate-limited (429) by Yahoo Finance. Add per-user daily/hourly limits on AI calls, request coalescing (so
      concurrent requests for AAPL only hit Yahoo/Claude once), and a longer cache TTL (e.g., 15–60 min).
  • Self-service account lifecycle
      • Currently users can only be created with the CLI (user add), and "Forgot password" in React is a #
      placeholder.
      • Add:
	  • Sign-up (POST /api/auth/register) — or invite-code-gated sign-up first if you want a controlled beta.
          • Email verification & password reset (hashed, short-lived, single-use tokens + a transactional email
          provider like Resend or Postmark).
          • Change password & "Sign out everywhere" (delete all sessions rows for user_id, also triggered
	  automatically on password change/reset).
	  • Self-service account deletion (DELETE /api/account) — required by GDPR (EU) and Apple App Store Guideline
	  5.1.1(v) if distributing the iOS app.
  • Hardening HTTP & sessions
      • Add Origin / Referer check on mutating requests (POST/PUT/PATCH/DELETE) alongside SameSite=Lax cookies.
      • Add security response headers middleware (Strict-Transport-Security, X-Content-Type-Options: nosniff, X-
      Frame-Options: DENY, Content-Security-Policy).
      • Switch sessions to sliding expiry (or longer TTL) and run periodic cleanup of expired sessions rows
      (currently only purged on login).
  ──────
  2. Product & App Store Readiness
  • Real FX rates: src/domain/Fx.hs currently uses hardcoded sample rates. For real multi-currency users, fetch and
  cache real daily rates (e.g. Frankfurter / ECB API is free with no key) and ideally store daily rate snapshots for
  historical net worth.
  • Market data reliability: Yahoo Finance's /v8/finance/chart is unofficial; with multiple users sharing one server
  IP, monitor for HTTP 429s and be ready to add a fallback/official provider (Twelve Data, EODHD, etc.) if usage
  grows.
  • Legal & GDPR basics: Privacy Policy, Terms of Service, data export (GET /api/account/export), and clear "not
  financial advice" disclaimers (already on investor profile & equity insights).
  • iOS / macOS app (~/Workspace/wanaka/financial/personal_financial_ios/project.yml):
      • Point default PF_SERVER_URL to your production HTTPS domain and hide/gate ServerSettingsView in Release
      builds.
      • Restrict NSAllowsLocalNetworking to Debug builds.
      • Include in-app Sign Up and Delete Account flows before App Store submission (TestFlight beta is more lenient,
      though still worth having).

  ──────
  3. Infrastructure & Operations

  • Managed DB that won't pause + automated backups: Free-tier Supabase pauses after 7 days of inactivity and caps
  connections. Move to a paid Postgres tier (Supabase Pro, Neon Launch, or Cloud SQL) with automated backups / PITR
  once real users store financial data.
  • Automated migrations: Replace manual psql -f db/migrations/... with a tracked migration runner (e.g. a
  schema_migrations table applied at deploy time) so production never drifts out of sync.
  • Monitoring & alerting: Add structured JSON logs, a /api/ready DB health check, uptime monitoring, and error
  tracking (e.g. Sentry) for backend, React, and iOS/macOS.
  • Staging environment & CI: Separate staging DB/app from production, run stack test, npm run build && lint, and
  swift test in CI, and add src/equity to line 17 of Dockerfile:17.
  ──────
  Suggested rollout path

  1. Friends & Family Beta (smallest lift): Keep CLI or invite-code sign-up, add login + AI rate limits, fix
  Dockerfile, replace sample FX rates with live daily ECB/Frankfurter rates, add password change/reset + DELETE
  /api/account, and deploy via TestFlight + HTTPS web.
  2. Public Launch: Add open registration with email verification, GDPR export + privacy/terms pages, paid non-
  pausing Postgres with backups, automated migrations, and monitoring/error tracking.
