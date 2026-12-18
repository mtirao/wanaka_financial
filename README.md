# Wanaka Personal Financial

Full-stack personal finance monorepo combining a **Haskell** monolith backend, a **React + TypeScript** web SPA, a native multiplatform **SwiftUI** app (**iPhone, iPad, and macOS**), and a native **Kotlin + Jetpack Compose** **Android** app.

```text
React SPA (Vite :5173) ──/api proxy──┐
iOS / iPadOS / macOS App ────────────┼──▶ personal_financial_backend (Haskell, :4000) ──▶ PostgreSQL
Android App (Kotlin / Compose) ──────┘
```

In production, the React SPA is built and served directly by the Haskell backend inside a single container on Google Cloud Run (backed by Supabase PostgreSQL).

## Repository Layout

| Directory | Description | Docs |
| --- | --- | --- |
| `personal_financial_backend/` | Single Haskell backend (`Servant` + `Warp` + `hasql`/`Rel8`), PostgreSQL schema & migrations, OpenAPI 3 spec, Dockerfile & Cloud Build config | [README](personal_financial_backend/README.md) · [CLAUDE.md](personal_financial_backend/CLAUDE.md) |
| `personal_financial_react/` | React 19 + TypeScript + Vite 8 + Tailwind CSS v4 web application | [README](personal_financial_react/README.md) · [CLAUDE.md](personal_financial_react/CLAUDE.md) |
| `personal_financial_ios/` | Native SwiftUI multiplatform app (`iOS 17+`, `iPadOS`, `macOS 14+`) + `PersonalFinancialKit` Swift package & generated OpenAPI client | [README](personal_financial_ios/README.md) · [CLAUDE.md](personal_financial_ios/CLAUDE.md) |
| `personal_financial_android/` | Native Kotlin + Jetpack Compose (Material 3) Android app (`minSdk 26`, `targetSdk 35`) + `:core` pure-JVM module & generated OpenAPI client | [CLAUDE.md](personal_financial_android/CLAUDE.md) |
| `scripts/` | Shared project scripts (local dev stack, GCP deployment, OpenAPI client generation, DB migrations, E2E API tests, app icon generator) | See [Scripts](#scripts) |
| `.agents/skills/` | Workspace AI agent skills (symlinked at `.claude/skills` and `.gemini/skills`) | [ui-designer](.agents/skills/ui-designer/SKILL.md) |
| `follow-up.md` | Production-readiness and rollout checklist | [follow-up.md](follow-up.md) |

## Features

- **Cookie-session authentication**: bcrypt password hashing, `HttpOnly; SameSite=Lax` `wanaka_session` cookies (optional persistent `rememberMe`), CLI user provisioning.
- **Profile & Preferences**: user profile management and configurable base currency with FX conversion.
- **Assets, Debts & Net Worth**: owned assets and liabilities with dated valuation histories, multi-currency conversion, category breakdowns, and net-worth history charts.
- **Daily Expenses**: quick expense logging by category, monthly summaries, day-by-day charts, period-over-period comparisons, and offline outbox sync on Apple platforms.
- **Shopping Lists & Price Comparison**: store catalog (with optional MapKit coordinates), reusable product catalog, shopping lists that complete into linked expenses, and cross-store normalized price comparisons.
- **Behavioral Nudges & North Star Savings Goal**: spending-pattern analysis to detect high-spend time/category windows, nudge history, and rescued-cash tracking.
- **Investor Profile & Yearly Review Gate**: financial capacity and risk tolerance scoring, target allocation, and an enforced annual review policy (`403 INVESTOR_PROFILE_REQUIRED` / `INVESTOR_PROFILE_EXPIRED`).
- **Equity Insights**: technical indicator signals (Yahoo Finance market data) with optional Claude AI summaries.

## Quick Start

### 1. Database & Backend Setup (once)

```bash
createdb wanaka_personal_financial
psql -d wanaka_personal_financial -f personal_financial_backend/db/schema.sql
cp personal_financial_backend/application.conf.example personal_financial_backend/application.conf
# Edit personal_financial_backend/application.conf with your local PostgreSQL credentials

# Create your first user (or import from legacy microservices via scripts/migrate_from_microservices.sh)
(cd personal_financial_backend && stack build && stack exec wanaka-personal-financial-backend -- user add you@example.com)
```

### 2. Run the Local Stack (Backend + React Web App)

Configure `personal_financial_react/.env.local` if you want the web app to talk to the real backend instead of the in-browser mock:

```env
BACKEND_URL=http://localhost:4000
VITE_API_BASE_URL=/api
VITE_USE_MOCK_AUTH=false
VITE_USE_MOCK_API=false
```

Start everything from the repository root:

```bash
scripts/dev-stack.sh start     # builds & starts backend (:4000) and React app (:5173)
scripts/dev-stack.sh status    # check ports, PIDs, and health
scripts/dev-stack.sh logs      # follow service logs in .dev-stack/logs/
scripts/dev-stack.sh stop      # stop managed services
```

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

All operational and developer scripts live in `scripts/` at the repository root:

| Script | Purpose |
| --- | --- |
| `scripts/dev-stack.sh` | Start, stop, restart, inspect status, and tail logs for the local Haskell backend + Vite React stack |
| `scripts/deploy-gcp.sh` | Set up GCP APIs/Artifact Registry/IAM (`setup`) and build + deploy the single-container stack to Cloud Run (`deploy`) |
| `scripts/test-endpoints.sh` | End-to-end `curl` integration suite exercising every backend endpoint against a throwaway PostgreSQL database (or an existing `BASE_URL`) |
| `scripts/generate-api-client.sh` | Normalize `personal_financial_backend/openapi.json` and regenerate the Swift `WanakaAPI` client (`--check` verifies it is up to date) |
| `scripts/generate-android-api-client.sh` | Normalize `personal_financial_backend/openapi.json` and regenerate the Kotlin Retrofit/Serialization OpenAPI client (`--check` verifies it is up to date) |
| `scripts/make-app-icon.swift` | Render the 1024×1024 app icon for iOS or macOS (`--mac`) |
| `scripts/migrate_to_supabase.sh` | Atomically apply schema and copy local PostgreSQL data to Supabase (`--dry-run`, `--truncate`, `--no-sessions`) |
| `scripts/migrate_from_microservices.sh` | One-off import from the retired `wanaka_authentication`, `wanaka_profiles`, and `wanaka_financial` databases |

## Testing & Verification

```bash
# Backend unit tests (warning-free)
(cd personal_financial_backend && stack test --ghc-options="-Werror")

# Backend end-to-end curl suite (uses a throwaway Postgres DB)
scripts/test-endpoints.sh

# React typecheck, production build, and linter
(cd personal_financial_react && npm run build && npm run lint)

# Swift core package unit tests
(cd personal_financial_ios/Packages/PersonalFinancialKit && swift test)

# Verify generated Swift & Android OpenAPI clients match backend spec
scripts/generate-api-client.sh --check
scripts/generate-android-api-client.sh --check

# Android core JVM tests, app unit tests, and debug APK build
(cd personal_financial_android && ./gradlew :core:test :app:testDebugUnitTest :app:assembleDebug)
```

## Deployment (Google Cloud Run + Supabase)

```bash
scripts/deploy-gcp.sh setup    # one-time: enable APIs, Artifact Registry repo & Secret Manager IAM
scripts/deploy-gcp.sh deploy   # build React SPA, build Docker image via Cloud Build, deploy to Cloud Run
```

See [CLAUDE.md](CLAUDE.md) / [AGENTS.md](AGENTS.md) for architecture conventions, cross-stack workflows, and agent instructions.
