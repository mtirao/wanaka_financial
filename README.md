# Wanaka Personal Financial

Full-stack personal finance monorepo combining an **Elixir / Phoenix 1.8 + LiveView** web application & JSON API, a native multiplatform **SwiftUI** app (**iPhone, iPad, and macOS**), and a native **Kotlin + Jetpack Compose** **Android** app — deployed on **Fly.io** (`https://finance.wanaka.com.ar`) and backed by **PostgreSQL (Supabase)**.

```text
Web Browser (Phoenix LiveView + PubSub) ─┐
iOS / iPadOS / macOS App (SwiftUI) ──────┼──▶ personal_financial_phoenix (:4000 / Fly.io :8080) ─┐
Android App (Kotlin / Compose) ──────────┘                                                        ├──▶ PostgreSQL (Supabase)
Equity Intelligence Web App (LiveView) ─────▶ equity_dashboard_phoenix   (:4001 / Fly.io :8080) ─┘
```

## Repository Layout

| Directory | Description | Docs |
| --- | --- | --- |
| `personal_financial_phoenix/` | Elixir 1.20 / Phoenix 1.8 monolith (Bandit, LiveView, PubSub, Ecto SQL, Oban, OpenApiSpex, Tailwind CSS v4, esbuild), PostgreSQL migrations, OpenAPI 3 spec, Dockerfile & `fly.toml` | [CLAUDE.md](personal_financial_phoenix/CLAUDE.md) |
| `equity_dashboard_phoenix/` | Standalone Elixir 1.20 / Phoenix 1.8 LiveView **Stock & Equity Intelligence Dashboard** (`:4001`) sharing the PostgreSQL DB (isolated `equity_dashboard_schema_migrations`), TradingView Lightweight Charts v5 candlestick/RSI/MACD charts, Yahoo/SEC EDGAR/Google News engine, and multi-tool Anthropic/Gemini/Antigravity AI research agent | [CLAUDE.md](equity_dashboard_phoenix/CLAUDE.md) |
| `personal_financial_ios/` | Native SwiftUI multiplatform app (`iOS 17+`, `iPadOS`, `macOS 14+`) + `PersonalFinancialKit` Swift package & generated OpenAPI client | [README](personal_financial_ios/README.md) · [CLAUDE.md](personal_financial_ios/CLAUDE.md) |
| `personal_financial_android/` | Native Kotlin + Jetpack Compose (Material 3) Android app (`minSdk 26`, `targetSdk 35`) + `:core` pure-JVM module & generated OpenAPI client | [CLAUDE.md](personal_financial_android/CLAUDE.md) |
| `scripts/` | Shared project scripts (local dev stack, Fly.io deploy/CLI, OpenAPI client generation, local env template, E2E API tests, app icon generator) | See [Scripts](#scripts) |
| `.agents/skills/` | Workspace AI agent skills (symlinked at `.claude/skills` and `.gemini/skills`) | [ui-designer](.agents/skills/ui-designer/SKILL.md) |

## Features

- **Real-Time LiveView Web App & Shared API**: Server-rendered Phoenix LiveView screens with Tailwind CSS v4, pure-HEEx SVG charts, and per-user **Phoenix PubSub** updates so changes recorded on iOS or Android appear live in open web dashboards.
- **Authentication & Self-Service Account Lifecycle**: bcrypt password hashing, `HttpOnly; SameSite=Lax` `wanaka_session` cookies (optional persistent `rememberMe`), configurable self-service registration (`invite` / `open` / `closed` modes), transactional email verification and password reset (Resend / Postmark / log via **Oban**), password change, sign out everywhere (`POST /api/auth/logout-all`), JSON account export, two-step password-confirmed account deletion, and production CLI user/invite provisioning.
- **Profile & Preferences**: user profile management and configurable base currency with live FX conversion.
- **Live & Historical FX Rates**: multi-provider live daily USD-anchored rates (ExchangeRate-API, Currency API, ECB/Frankfurter, or custom endpoint) cached in a supervised `GenServer`, persisted in PostgreSQL (`fx_rate_snapshots`), scheduled daily via **Oban** (`FxSnapshotWorker`), with bounded on-demand historical backfill.
- **Assets, Debts & Net Worth**: owned assets and liabilities with dated valuation histories, equity share quantities with automatic daily market-close valuation updates (**Oban** `EquityValuationWorker` at `22:30 UTC`), date-accurate multi-currency historical conversion, category breakdowns, and net-worth history charts.
- **Daily Expenses**: quick expense logging by category, monthly summaries, day-by-day charts, period-over-period comparisons, and offline outbox sync on Apple & Android platforms.
- **Shopping Lists & Price Comparison**: store catalog (with optional coordinates), reusable product catalog, shopping lists that complete into linked expenses, and cross-store normalized price comparisons.
- **Behavioral Nudges & North Star Savings Goal**: spending-pattern analysis to detect high-spend time/category windows, nudge history, and rescued-cash tracking.
- **Investor Profile & Yearly Review Gate**: financial capacity and risk tolerance scoring, target allocation, and an enforced annual review policy (`403 INVESTOR_PROFILE_REQUIRED` / `INVESTOR_PROFILE_EXPIRED`).
- **Equity Insights**: technical indicator signals (Yahoo Finance / Twelve Data / EODHD provider chain) with per-user selectable AI narratives (**Anthropic Claude**, **Google Gemini API**, or **Antigravity Agent**), configurable models in Profile, and per-user quotas.

## Quick Start

### 1. Database & Phoenix Setup (once)

```bash
createdb wanaka_personal_financial

# Optional: configure local secret env vars (RESEND_API_KEY, ANTHROPIC_API_KEY, etc.)
cp scripts/env.local.example.sh scripts/env.local.sh

(
  cd personal_financial_phoenix
  mix setup
  mix run -e 'PersonalFinancial.Release.user_add("you@example.com", "your-password")'
)
```

### 2. Run Locally (Phoenix on `:4000` & Equity Intelligence on `:4001`)

```bash
scripts/dev-stack.sh start            # starts personal_financial_phoenix on :4000
scripts/dev-stack.sh start equities   # starts equity_dashboard_phoenix on :4001
scripts/dev-stack.sh start all        # starts both apps side-by-side (:4000 + :4001)
scripts/dev-stack.sh status           # check port, PID, and health of both apps
scripts/dev-stack.sh logs [equities]  # follow server logs
scripts/dev-stack.sh stop [equities|all]
```

Open `http://localhost:4000` (Personal Financial) and `http://localhost:4001` (Equity Intelligence — signs in with the exact same Wanaka credentials).

### 3. Run the iOS / iPadOS / macOS App

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
(cd personal_financial_ios && xcodegen generate && open PersonalFinancial.xcodeproj)
```

### 4. Build & Test the Android App (Kotlin + Jetpack Compose)

```bash
(cd personal_financial_android && ./gradlew :core:test :app:testDebugUnitTest :app:assembleDebug)
```

Install `personal_financial_android/app/build/outputs/apk/debug/app-debug.apk` on an Android emulator (defaults to `http://10.0.2.2:4000/api`) or physical device.

## Scripts

| Script | Purpose |
| --- | --- |
| `scripts/dev-stack.sh` | Start, stop, restart, inspect status, and tail logs for local `personal_financial_phoenix` (`:4000`) and `equity_dashboard_phoenix` (`:4001`) |
| `scripts/env.local.example.sh` | Template for git-ignored `scripts/env.local.sh` holding local `RESEND_API_KEY` / `ANTHROPIC_API_KEY` / `GEMINI_API_KEY` / `FX_PROVIDER_URL` |
| `scripts/deploy-phoenix-fly.sh` | Set up Fly.io app (`setup`), build Elixir release + run `/app/bin/migrate` + deploy (`deploy`), check status/logs, or run production release CLI (`cli`) |
| `scripts/deploy-equities-fly.sh` | Set up and deploy `equity_dashboard_phoenix` (`wanaka-equity-dashboard-phx`, `equities.wanaka.com.ar`) to Fly.io |
| `scripts/test-endpoints.sh` | End-to-end `curl` integration suite exercising every `/api/*` endpoint against a throwaway PostgreSQL database (or existing `BASE_URL`) |
| `scripts/generate-api-client.sh` | Normalize `personal_financial_phoenix/openapi.json` and regenerate the Swift `WanakaAPI` client (`--check` verifies it is up to date) |
| `scripts/generate-android-api-client.sh` | Normalize `personal_financial_phoenix/openapi.json` and regenerate the Kotlin Retrofit/Serialization OpenAPI client (`--check` verifies it is up to date) |
| `scripts/make-app-icon.swift` | Render the 1024×1024 app icon for iOS or macOS (`--mac`) |

## Testing & Verification

```bash
# Personal Financial Phoenix warning-free compile & tests
(cd personal_financial_phoenix && mix compile --warnings-as-errors && mix test --warnings-as-errors)

# Equity Intelligence Dashboard assets, dev/prod compile & tests
(cd equity_dashboard_phoenix && mix assets.build && mix compile --warnings-as-errors && MIX_ENV=prod mix compile --warnings-as-errors && mix test --warnings-as-errors)

# End-to-end curl API suite (uses a throwaway Postgres DB)
scripts/test-endpoints.sh

# Swift core package unit tests
(cd personal_financial_ios/Packages/PersonalFinancialKit && swift test)

# Android core JVM tests, app unit tests, and debug APK build
(cd personal_financial_android && ./gradlew :core:test :app:testDebugUnitTest :app:assembleDebug)
```

## Deployment (Fly.io + Supabase + Cloudflare)

```bash
# Wanaka Personal Financial (finance.wanaka.com.ar)
scripts/deploy-phoenix-fly.sh setup     # one-time: create Fly app, stage SECRET_KEY_BASE & verify DATABASE_URL
scripts/deploy-phoenix-fly.sh deploy    # build Elixir release, run /app/bin/migrate, deploy to Fly.io
scripts/deploy-phoenix-fly.sh status    # inspect Fly machine status and /api/health
scripts/deploy-phoenix-fly.sh logs      # tail live Fly logs

# Wanaka Equity Intelligence (equities.wanaka.com.ar)
scripts/deploy-equities-fly.sh setup    # one-time: create Fly app, stage SECRET_KEY_BASE & verify shared DATABASE_URL
scripts/deploy-equities-fly.sh deploy   # build Elixir release, run /app/bin/migrate, deploy to Fly.io
scripts/deploy-equities-fly.sh status   # inspect Fly machine status and /api/health
scripts/deploy-equities-fly.sh logs     # tail live Fly logs
```

## Invites & Operations CLI

All administrative tasks live in `PersonalFinancial.Release` (`personal_financial_phoenix/lib/personal_financial/release.ex`).

### Production (Fly.io)

Use Elixir's `~s(...)` string sigil to avoid double-quote escaping issues inside `fly ssh console`:

```bash
# Create an invite code AND send the invitation email via Resend
# Optional opts: days: <int>, uses: <int> (default 1), note: ~s(...)
scripts/deploy-phoenix-fly.sh cli 'PersonalFinancial.Release.invite_send(~s(friend@example.com), days: 7)'

# Generate an invite code without sending email (prints the code to share manually)
scripts/deploy-phoenix-fly.sh cli 'PersonalFinancial.Release.invite_create(uses: 1, days: 7)'

# List all invite codes and their status (active / exhausted / expired / revoked)
scripts/deploy-phoenix-fly.sh cli 'PersonalFinancial.Release.invite_list()'

# Revoke an invite code
scripts/deploy-phoenix-fly.sh cli 'PersonalFinancial.Release.invite_revoke(~s(CODE_HERE))'

# Create a user or reset a password directly
scripts/deploy-phoenix-fly.sh cli 'PersonalFinancial.Release.user_add(~s(user@example.com), ~s(password))'
scripts/deploy-phoenix-fly.sh cli 'PersonalFinancial.Release.user_password(~s(user@example.com), ~s(new-password))'

# Trigger on-demand FX snapshot or daily equity market-close sync
scripts/deploy-phoenix-fly.sh cli 'PersonalFinancial.Release.fx_snapshot()'
scripts/deploy-phoenix-fly.sh cli 'PersonalFinancial.Release.sync_equity_valuations()'
```

### Local

Run the same helpers locally via `mix run --no-start` (source `scripts/env.local.sh` first if you want `invite_send/2` to deliver real email via Resend instead of logging):

```bash
(cd personal_financial_phoenix && mix run --no-start -e 'PersonalFinancial.Release.invite_send("friend@example.com", days: 7)')
(cd personal_financial_phoenix && mix run --no-start -e 'PersonalFinancial.Release.invite_create(uses: 1, days: 7)')
(cd personal_financial_phoenix && mix run --no-start -e 'PersonalFinancial.Release.invite_list()')
(cd personal_financial_phoenix && mix run --no-start -e 'PersonalFinancial.Release.sync_equity_valuations()')
```

See [CLAUDE.md](CLAUDE.md) / [AGENTS.md](AGENTS.md) for architecture conventions, cross-stack workflows, and agent instructions.
