# Personal Financial — Monorepo Guide

This repository (`/Users/mtirao/Workspace/wanaka/finance`) is the unified monorepo for **Wanaka Personal Financial**, containing the Elixir / Phoenix 1.8 backend & LiveView web app, the native Apple SwiftUI app (iOS / iPadOS / macOS), the native Android Kotlin + Jetpack Compose app, shared operational scripts, and workspace agent skills.

## Repository Structure

```text
/Users/mtirao/Workspace/wanaka/finance/
├── personal_financial_phoenix/   # Elixir 1.20 / Phoenix 1.8 (Bandit + LiveView + PubSub + Ecto + Oban) API & Web App (:4000)
├── equity_dashboard_phoenix/     # Elixir 1.20 / Phoenix 1.8 LiveView Equity Intelligence Dashboard (:4001, shared DB)
├── personal_financial_ios/       # Swift 6 / SwiftUI multiplatform app (iOS 17+, iPadOS, macOS 14+)
│   ├── PersonalFinancial/        # Multiplatform SwiftUI app target (generated via project.yml + XcodeGen)
│   ├── Packages/PersonalFinancialKit/  # UI-free Swift package + generated WanakaAPI client
│   └── Tools/OpenAPIGenerator/   # Pinned swift-openapi-generator CLI package
├── personal_financial_android/   # Kotlin 2.1 / Jetpack Compose (Material 3) Android app (minSdk 26, targetSdk 35)
│   ├── core/                     # Pure-JVM Kotlin domain, outbox & generated OpenAPI client
│   └── app/                      # Jetpack Compose Android app (adaptive Phone/Tablet, osmdroid map, notifications)
├── scripts/                      # Root-level scripts for dev stack, Fly.io deploy, E2E tests & OpenAPI codegen
├── .agents/skills/               # Workspace skills (symlinked at .claude/skills and .gemini/skills)
├── .dev-stack/                   # Runtime logs & PIDs for scripts/dev-stack.sh (git-ignored)
├── README.md                     # Human-facing overview & quick start
└── CLAUDE.md / AGENTS.md         # Monorepo agent instructions (keep identical)
```

Read the subproject-specific `CLAUDE.md` / `AGENTS.md` before making deep changes inside a subproject:
- Phoenix backend, LiveView, PubSub, Oban & API conventions: [personal_financial_phoenix/CLAUDE.md](personal_financial_phoenix/CLAUDE.md)
- Equity Intelligence Dashboard, market data, agentic AI & charts: [equity_dashboard_phoenix/CLAUDE.md](equity_dashboard_phoenix/CLAUDE.md)
- Apple multiplatform app, offline outbox & XcodeGen: [personal_financial_ios/CLAUDE.md](personal_financial_ios/CLAUDE.md)
- Android Kotlin + Jetpack Compose app, OpenAPI codegen & offline outbox: [personal_financial_android/CLAUDE.md](personal_financial_android/CLAUDE.md)

## Architecture & Cross-Stack Invariants

```text
Web Browser (Phoenix LiveView + PubSub) ─┐
iOS / iPadOS / macOS App (SwiftUI) ──────┼──▶ personal_financial_phoenix (:4000 / Fly.io) ──▶ PostgreSQL (Supabase)
Android App (Kotlin / Compose) ──────────┘
```

1. **Single source of truth for the API**: `personal_financial_phoenix/lib/personal_financial_web/router.ex` and `api_spec.ex` define the HTTP API under `/api` (45 paths / 76 operations) and export `personal_financial_phoenix/openapi.json`. The Swift (`WanakaAPI`) and Kotlin Retrofit clients are generated from that spec via `scripts/generate-api-client.sh` and `scripts/generate-android-api-client.sh` (never edit generated files by hand).
2. **Exact JSON numbers for `Decimal`**: Monetary and quantity `Decimal` fields are serialized as unquoted JSON numbers via `PersonalFinancial.JsonNumber.encode/1` (`Jason.Fragment`) so Swift and Kotlin clients decode numeric fields cleanly.
3. **Cookie-session auth & self-service account lifecycle (no JWTs in clients)**: `POST /api/auth/login`, `POST /api/auth/register`, and LiveView browser form posts (`/session/login`, `/session/register`) set an `HttpOnly; SameSite=Lax` `wanaka_session` cookie backed by SHA-256 hashed tokens in PostgreSQL. Clients never store auth tokens and treat any `401` on a data call as signed out. Registration supports `invite` / `open` / `closed` modes (`AUTH_REGISTRATION_MODE`), optional email verification (`AUTH_REQUIRE_EMAIL_VERIFICATION`), password reset/change, sign out everywhere (`POST /api/auth/logout-all`), and two-step account deletion (`POST /api/account/delete-confirmation` + `DELETE /api/account`).
4. **Owner isolation**: Every user-owned table has `user_id` (`ON DELETE CASCADE`) and every query filters by the authenticated `current_user.user_id`. Missing and other-user IDs both return `404`.
5. **Investor profile yearly-review gate**: Recording/editing assets, debts, valuations, expenses, and shopping data requires a current investor profile (assessed within the last year), otherwise the backend returns `403 INVESTOR_PROFILE_REQUIRED` or `403 INVESTOR_PROFILE_EXPIRED` (and LiveView prompts for assessment). Account/auth endpoints, behavioral nudges (`/api/nudges`), equity insights (`/api/equities/*`), reads, deletes, `/api/profile`, `/api/preferences`, and `PUT /api/investor-profile` stay ungated. Keep scoring and policy rules in sync between `personal_financial_phoenix` (`InvestorProfiles.Scoring`, `InvestorProfiles.Policy`), `personal_financial_ios`, and `personal_financial_android`.
6. **Real-time PubSub sync**: Domain contexts broadcast per-user events via `PersonalFinancial.Events` (`"user:#{user_id}"`) so mutations from iOS/Android (`/api/*`) live-update open LiveView web sessions.
7. **Shared domain vocabulary**:
   - Asset categories: `cash`, `bank_account`, `equity`, `crypto`, `retirement`, `real_estate`, `vehicle`, `other`
   - Debt categories: `mortgage`, `car_loan`, `personal_loan`, `credit_card`, `student_loan`, `other_debt`
   - Expense categories: `groceries`, `dining`, `transportation`, `entertainment`, `fitness`, `housing`, `utilities`, `health`, `shopping`, `education`, `travel`, `other`
   - Calendar dates are `YYYY-MM-DD` local dates.
   - Money values use 2 decimal places (`numeric(20,2)` in Postgres, `Decimal` in Elixir & Swift); liability values are stored as positive amounts owed.
8. **Error envelope**: Every non-2xx API response is `{"errorCode", "errorMessage", "errorDetails"}`.

## Project Skills

Workspace skills live in `.agents/skills/` (symlinked to `.claude/skills/` and `.gemini/skills/`):

- **`ui-designer`** ([.agents/skills/ui-designer/SKILL.md](.agents/skills/ui-designer/SKILL.md)): Cross-platform design tokens, unified modal/sheet blueprints (`modal_components.ex` on Web, `SheetChrome.swift` on Apple, `SheetChrome.kt` on Android), layout rules, Swift Charts gotchas, loading feedback, and accessibility conventions. **Always consult this skill before creating or modifying UI views or sheets on Web, Apple, or Android.**

## Root Scripts (`scripts/`)

Run scripts from the repository root (`/Users/mtirao/Workspace/wanaka/finance`):

| Script | Usage |
| --- | --- |
| `scripts/dev-stack.sh` | `start\|stop\|restart\|status\|logs [phoenix\|equities\|all] [--no-build] [--force]` — compiles, builds LiveView assets, applies `mix ecto.migrate`, sources git-ignored `scripts/env.local.sh` if present, and manages local `personal_financial_phoenix` (`:4000`) and/or `equity_dashboard_phoenix` (`:4001`), storing state in `.dev-stack/`. |
| `scripts/env.local.example.sh` | Copy to git-ignored `scripts/env.local.sh` to supply local `RESEND_API_KEY`, `ANTHROPIC_API_KEY`, `GEMINI_API_KEY`, `FX_PROVIDER_URL`, and other secret env vars. |
| `scripts/deploy-phoenix-fly.sh` | `setup`, `deploy [--ha]`, `status`, `logs`, or `cli '<Release expr>'` — builds the Elixir release on Fly.io Depot, runs `/app/bin/migrate`, and deploys to `wanaka-personal-financial-phx` (`https://finance.wanaka.com.ar`). |
| `scripts/deploy-equities-fly.sh` | `setup`, `deploy [--ha]`, `status`, `logs`, or `cli '<Release expr>'` — builds `equity_dashboard_phoenix` on Fly.io Depot, runs `/app/bin/migrate` (isolated `equity_dashboard_schema_migrations`), and deploys to `wanaka-equity-dashboard-phx` (`https://equities.wanaka.com.ar`). |
| `scripts/test-endpoints.sh` | Runs the end-to-end `curl` API test suite against a throwaway PostgreSQL DB + local Phoenix server (or existing `BASE_URL=... TEST_USER=... TEST_PASS=...`). Set `NO_BUILD=1` to skip `mix compile`. |
| `scripts/generate-api-client.sh` | `[path/to/openapi.json]` or `--check` — normalizes `personal_financial_phoenix/openapi.json` and regenerates `personal_financial_ios/Packages/PersonalFinancialKit/Sources/WanakaAPI/Generated/`. |
| `scripts/generate-android-api-client.sh` | `[path/to/openapi.json]` or `--check` — normalizes `personal_financial_phoenix/openapi.json` and regenerates `personal_financial_android/core/src/generated/kotlin/`. |
| `scripts/make-app-icon.swift` | `swift scripts/make-app-icon.swift [--mac] <output.png>` — renders the 1024×1024 emerald→sky app icon. |

## Subproject Commands & Verification

### Phoenix Backend & LiveView Web App (`personal_financial_phoenix/`)
- Toolchain: Elixir 1.20+ / Erlang/OTP 29, Phoenix 1.8 (Bandit), Ecto SQL + Postgrex (`migration_source: "ecto_schema_migrations"`), Oban 2.24, Tailwind CSS v4, esbuild.
- Build assets, compile warning-free & run tests:
  ```bash
  (cd personal_financial_phoenix && mix assets.build && mix compile --warnings-as-errors && mix test --warnings-as-errors)
  ```
- Regenerate OpenAPI spec (no DB needed):
  ```bash
  (cd personal_financial_phoenix && mix run --no-start -e 'PersonalFinancial.Release.openapi_json()' > openapi.json)
  ```
- Run Ecto database migrations:
  ```bash
  (cd personal_financial_phoenix && mix ecto.migrate)
  ```
- Manage users, invite codes, and FX snapshots locally (or via `scripts/deploy-phoenix-fly.sh cli '...'` in production):
  ```bash
  (cd personal_financial_phoenix && mix run --no-start -e 'PersonalFinancial.Release.user_add("you@example.com", "password")')
  (cd personal_financial_phoenix && mix run --no-start -e 'PersonalFinancial.Release.invite_create(uses: 1, days: 7)')
  (cd personal_financial_phoenix && mix run --no-start -e 'PersonalFinancial.Release.invite_list()')
  (cd personal_financial_phoenix && mix run --no-start -e 'PersonalFinancial.Release.fx_snapshot()')
  ```

### Equity Intelligence Dashboard (`equity_dashboard_phoenix/`)
- Standalone Elixir 1.20 / Phoenix 1.8 LiveView app on local port `:4001` sharing the same PostgreSQL DB via isolated `migration_source: "equity_dashboard_schema_migrations"`.
- Build assets, compile dev & prod warning-free, and run tests:
  ```bash
  (cd equity_dashboard_phoenix && mix assets.build && mix compile --warnings-as-errors && MIX_ENV=prod mix compile --warnings-as-errors && mix test --warnings-as-errors)
  ```

### iOS / iPadOS / macOS App (`personal_financial_ios/`)
- XcodeGen owns the project: edit `personal_financial_ios/project.yml` (never `.xcodeproj` by hand), then run `(cd personal_financial_ios && xcodegen generate)`.
- Set `export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` when running CLI builds.
- Core Swift package tests (no simulator required):
  ```bash
  (cd personal_financial_ios/Packages/PersonalFinancialKit && swift test)
  ```
- Compile checks (iOS Simulator & macOS):
  ```bash
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
  xcodebuild -project personal_financial_ios/PersonalFinancial.xcodeproj -scheme PersonalFinancial \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath personal_financial_ios/build/DerivedData CODE_SIGNING_ALLOWED=NO build
  xcodebuild -project personal_financial_ios/PersonalFinancial.xcodeproj -scheme PersonalFinancial \
    -destination 'platform=macOS' -derivedDataPath personal_financial_ios/build/DerivedData CODE_SIGNING_ALLOWED=NO build
  ```

### Android App (`personal_financial_android/`)
- Pure-JVM `:core` unit tests (no emulator required):
  ```bash
  (cd personal_financial_android && ./gradlew :core:test)
  ```
- Android app unit tests, lint, and debug APK build:
  ```bash
  (cd personal_financial_android && ./gradlew :app:testDebugUnitTest :app:lintDebug :app:assembleDebug)
  ```
- Regenerate Kotlin OpenAPI client:
  ```bash
  scripts/generate-android-api-client.sh
  ```

## Cross-Stack API Change Workflow

Whenever you add or modify an HTTP endpoint:
1. Update `personal_financial_phoenix/lib/personal_financial_web/router.ex`, controllers, domain contexts (including `PersonalFinancial.Events.broadcast/2`), `api_spec.ex`, and Ecto migrations in `priv/repo/migrations/` if altering tables.
2. Run `(cd personal_financial_phoenix && mix compile --warnings-as-errors && mix test --warnings-as-errors)`.
3. Regenerate the OpenAPI spec: `(cd personal_financial_phoenix && mix run --no-start -e 'PersonalFinancial.Release.openapi_json()' > openapi.json)`.
4. Regenerate the Swift & Android API clients: `scripts/generate-api-client.sh` and `scripts/generate-android-api-client.sh`, update clients/views as needed, and run tests/builds.
5. Update and run `scripts/test-endpoints.sh` to verify end-to-end behavior against a throwaway PostgreSQL database.
