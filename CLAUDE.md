# Personal Financial — Monorepo Guide

This repository (`/Users/mtirao/Workspace/wanaka/finance`) is the unified monorepo for **Wanaka Personal Financial**, containing the Haskell backend, the React web SPA, the native Apple SwiftUI app (iOS / iPadOS / macOS), the native Android Kotlin + Jetpack Compose app, shared operational scripts, and workspace agent skills.

## Repository Structure

```text
/Users/mtirao/Workspace/wanaka/finance/
├── personal_financial_backend/   # Haskell (Servant + Warp + hasql/Rel8) monolith API & SPA host (:4000)
├── personal_financial_react/     # React 19 + TypeScript 7 + Vite 8 + Tailwind CSS v4 web SPA (:5173)
├── personal_financial_ios/       # Swift 6 / SwiftUI multiplatform app (iOS 17+, iPadOS, macOS 14+)
│   ├── PersonalFinancial/        # Multiplatform SwiftUI app target (generated via project.yml + XcodeGen)
│   ├── Packages/PersonalFinancialKit/  # UI-free Swift package + generated WanakaAPI client
│   └── Tools/OpenAPIGenerator/   # Pinned swift-openapi-generator CLI package
├── personal_financial_android/   # Kotlin 2.1 / Jetpack Compose (Material 3) Android app (minSdk 26, targetSdk 35)
│   ├── core/                     # Pure-JVM Kotlin domain, outbox & generated OpenAPI client
│   └── app/                      # Jetpack Compose Android app (adaptive Phone/Tablet, osmdroid map, notifications)
├── scripts/                      # Root-level scripts for dev stack, deploy, E2E tests, OpenAPI & migrations
├── .agents/skills/               # Workspace skills (symlinked at .claude/skills and .gemini/skills)
├── .dev-stack/                   # Runtime logs & PIDs for scripts/dev-stack.sh (git-ignored)
├── README.md                     # Human-facing overview & quick start
└── CLAUDE.md / AGENTS.md         # Monorepo agent instructions (keep identical)
```

Read the subproject-specific `CLAUDE.md` / `AGENTS.md` before making deep changes inside a subproject:
- Backend internals & API conventions: [personal_financial_backend/CLAUDE.md](personal_financial_backend/CLAUDE.md)
- React SPA structure, mock mode & charts: [personal_financial_react/CLAUDE.md](personal_financial_react/CLAUDE.md)
- Apple multiplatform app, offline outbox & XcodeGen: [personal_financial_ios/CLAUDE.md](personal_financial_ios/CLAUDE.md)
- Android Kotlin + Jetpack Compose app, OpenAPI codegen & offline outbox: [personal_financial_android/CLAUDE.md](personal_financial_android/CLAUDE.md)

## Architecture & Cross-Stack Invariants

```text
React SPA (Vite :5173) ──/api proxy──┐
iOS / iPadOS / macOS App ────────────┼──▶ personal_financial_backend (:4000) ──▶ PostgreSQL (wanaka_personal_financial)
Android App (Kotlin / Compose) ──────┘
```

1. **Single source of truth for the API**: `personal_financial_backend/src/api/Api.hs` and `ApiDocs.hs` define the HTTP API under `/api` and generate `personal_financial_backend/openapi.json`. The Swift (`WanakaAPI`) and Kotlin Retrofit clients are generated directly from that file via `scripts/generate-api-client.sh` and `scripts/generate-android-api-client.sh` (never edit generated files by hand).
2. **Cookie-session auth & self-service account lifecycle (no JWTs in clients)**: `POST /api/auth/login` and `POST /api/auth/register` set an `HttpOnly; SameSite=Lax` `wanaka_session` cookie backed by SHA-256 hashed tokens in PostgreSQL. Clients never store auth tokens and treat any `401` on a data call as signed out. Registration supports `invite` / `open` / `closed` modes (`AUTH_REGISTRATION_MODE`), optional email verification (`AUTH_REQUIRE_EMAIL_VERIFICATION`), password reset/change, sign out everywhere (`POST /api/auth/logout-all`), and two-step account deletion (`POST /api/account/delete-confirmation` + `DELETE /api/account`).
3. **Owner isolation**: Every user-owned table has `user_id` (`ON DELETE CASCADE`) and every backend query filters by the authenticated `CurrentUser.userId`. Missing and other-user IDs both return `404`.
4. **Investor profile yearly-review gate**: Recording/editing assets, debts, valuations, expenses, and shopping data requires a current investor profile (assessed within the last year), otherwise the backend returns `403 INVESTOR_PROFILE_REQUIRED` or `403 INVESTOR_PROFILE_EXPIRED`. Account/auth endpoints, behavioral nudges (`/api/nudges`), reads, deletes, `/api/profile`, `/api/preferences`, and `PUT /api/investor-profile` stay ungated. Keep scoring and policy rules in sync between `personal_financial_backend` (`InvestorScoring.hs`, `InvestorProfilePolicy.hs`), `personal_financial_react` (`features/investor-profile/scoring.ts`, `policy.ts`), `personal_financial_ios`, and `personal_financial_android`.
5. **Shared domain vocabulary**:
   - Asset categories: `cash`, `bank_account`, `equity`, `crypto`, `retirement`, `real_estate`, `vehicle`, `other`
   - Debt categories: `mortgage`, `car_loan`, `personal_loan`, `credit_card`, `student_loan`, `other_debt`
   - Expense categories: `groceries`, `dining`, `transportation`, `entertainment`, `fitness`, `housing`, `utilities`, `health`, `shopping`, `education`, `travel`, `other`
   - Calendar dates are `YYYY-MM-DD` local dates (never UTC-shifted `new Date('YYYY-MM-DD')`).
   - Money values use 2 decimal places (`numeric(20,2)` in Postgres, `Decimal` in Swift); liability values are stored as positive amounts owed.
6. **Error envelope**: Every non-2xx backend response is `{"errorCode", "errorMessage", "errorDetails"}`.

## Project Skills

Workspace skills live in `.agents/skills/` (symlinked to `.claude/skills/` and `.gemini/skills/` so Claude Code, Gemini/Antigravity, and other agents discover the same files without duplication):

- **`ui-designer`** ([.agents/skills/ui-designer/SKILL.md](.agents/skills/ui-designer/SKILL.md)): Design tokens, SwiftUI component patterns, multiplatform (`iPhone` / `iPad` / `macOS`) layout rules, Swift Charts gotchas, and accessibility identifiers for `personal_financial_ios/`. **Always consult this skill before creating or modifying SwiftUI views.**

## Root Scripts (`scripts/`)

Run scripts from the repository root (`/Users/mtirao/Workspace/wanaka/finance`):

| Script | Usage |
| --- | --- |
| `scripts/dev-stack.sh` | `start\|stop\|restart\|status\|logs [backend\|web] [--no-build] [--force]` — auto-runs `migrate up`, sources git-ignored `scripts/env.local.sh` if present, and manages local backend (`:4000`) and Vite (`:5173`), storing state in `.dev-stack/`. |
| `scripts/env.local.example.sh` | Copy to git-ignored `scripts/env.local.sh` to supply local `RESEND_API_KEY`, `ANTHROPIC_API_KEY`, and other secret env vars to `dev-stack.sh`. |
| `scripts/deploy-gcp.sh` | `setup`, `deploy [--skip-build] [--skip-migrate]`, or `migrate [TAG]` — builds React SPA, stages `dist/` into `personal_financial_backend/public/`, submits Cloud Build (`cloudbuild.yaml`), runs the pre-deploy Cloud Run migration job (`personal-financial-migrate`), and deploys to Cloud Run. |
| `scripts/test-endpoints.sh` | Runs the end-to-end `curl` API test suite against a throwaway PostgreSQL DB (or existing `BASE_URL=... TEST_USER=... TEST_PASS=...`). Set `NO_BUILD=1` to skip `stack build`. |
| `scripts/generate-api-client.sh` | `[path/to/openapi.json]` or `--check` — normalizes `personal_financial_backend/openapi.json` and regenerates `personal_financial_ios/Packages/PersonalFinancialKit/Sources/WanakaAPI/Generated/`. |
| `scripts/generate-android-api-client.sh` | `[path/to/openapi.json]` or `--check` — normalizes `personal_financial_backend/openapi.json` and regenerates `personal_financial_android/core/src/generated/kotlin/`. |
| `scripts/make-app-icon.swift` | `swift scripts/make-app-icon.swift [--mac] <output.png>` — renders the 1024×1024 emerald→sky app icon. |

`personal_financial_react/package.json` also exposes convenience aliases (`npm run stack:start|stop|restart|status` and `npm run deploy:gcp`) that delegate to `../scripts/...`.

## Subproject Commands & Verification

### Backend (`personal_financial_backend/`)
- Toolchain: system GHC 9.10.3 (`ghcup`), Stack resolver `lts-24.44` (`system-ghc: true`, `install-ghc: false`). Edit `package.yaml` (not the generated `.cabal` file).
- Build & test (warning-free):
  ```bash
  (cd personal_financial_backend && stack test --ghc-options="-Werror")
  ```
- Regenerate OpenAPI spec (no DB needed):
  ```bash
  (cd personal_financial_backend && stack exec wanaka-personal-financial-backend -- --openapi > openapi.json)
  ```
- Run database migrations:
  ```bash
  (cd personal_financial_backend && stack exec wanaka-personal-financial-backend -- migrate status)
  (cd personal_financial_backend && stack exec wanaka-personal-financial-backend -- migrate up)
  ```
- Manage users, invite codes, and FX snapshots:
  ```bash
  (cd personal_financial_backend && stack exec wanaka-personal-financial-backend -- user add <username>)
  (cd personal_financial_backend && stack exec wanaka-personal-financial-backend -- user password <username>)
  (cd personal_financial_backend && stack exec wanaka-personal-financial-backend -- invite create [--uses N] [--days D] [--note TEXT])
  (cd personal_financial_backend && stack exec wanaka-personal-financial-backend -- invite send <email> [--uses N] [--days D] [--note TEXT])
  (cd personal_financial_backend && stack exec wanaka-personal-financial-backend -- invite list)
  (cd personal_financial_backend && stack exec wanaka-personal-financial-backend -- invite revoke <code>)
  (cd personal_financial_backend && stack exec wanaka-personal-financial-backend -- fx snapshot)
  (cd personal_financial_backend && stack exec wanaka-personal-financial-backend -- fx backfill --from YYYY-MM-DD --to YYYY-MM-DD)
  ```
- Note: When adding a new source directory to `personal_financial_backend/package.yaml`, also add it to the dependency-caching `mkdir -p` line in `personal_financial_backend/Dockerfile`.

### React Web App (`personal_financial_react/`)
- Always run build and lint after edits:
  ```bash
  (cd personal_financial_react && npm run build && npm run lint)
  ```
- Dev server proxies `/api` → `http://localhost:4000` (configured via `BACKEND_URL` in `.env.local`).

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
1. Update `personal_financial_backend/src/api/Api.hs`, handlers, `Server.hs`, `ApiDocs.hs`, and `db/schema.sql` (+ `db/migrations/` if altering existing tables).
2. Run `(cd personal_financial_backend && stack test --ghc-options="-Werror")`.
3. Regenerate the OpenAPI spec: `(cd personal_financial_backend && stack exec wanaka-personal-financial-backend -- --openapi > openapi.json)`.
4. Regenerate the Swift & Android API clients: `scripts/generate-api-client.sh` and `scripts/generate-android-api-client.sh`, update clients/views as needed, and run tests/builds.
5. Update `personal_financial_react/src/features/<feature>/api.ts` (and `mockApi.ts` if applicable) and run `(cd personal_financial_react && npm run build && npm run lint)`.
6. Update and run `scripts/test-endpoints.sh` to verify end-to-end behavior against a throwaway PostgreSQL database.
