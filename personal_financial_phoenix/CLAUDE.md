# CLAUDE.md — personal_financial_phoenix

Unified Elixir / Phoenix 1.8 backend & LiveView web application for **Wanaka Personal Financial**, serving both the real-time web app (`https://finance.wanaka.com.ar`) and the `/api/*` JSON API consumed by the Swift (iOS/iPadOS/macOS) and Kotlin (Android) apps.

## Stack & Invariants

- **Runtime**: Elixir 1.20 / Erlang/OTP 29, Phoenix 1.8 (Bandit), Phoenix LiveView + PubSub, Ecto SQL + Postgrex, Oban 2.24, OpenApiSpex 3.22, Bcrypt (`bcrypt_elixir`), Req, Tailwind CSS v4, esbuild.
- **Database**: PostgreSQL (Supabase in production) with `migration_source: "ecto_schema_migrations"` and Oban v14 tables (`oban_jobs`, `oban_peers`).
- **Exact JSON numbers**: Monetary and quantity `Decimal` fields are serialized via `PersonalFinancial.JsonNumber.encode/1` (`Jason.Fragment`) so Swift (`WanakaAPI`) and Kotlin (`Retrofit`) receive exact JSON numbers instead of strings.
- **Cookie-session auth**: `wanaka_session` HttpOnly `SameSite=Lax` cookie holding a 32-byte Base64URL-unpadded token, stored as lowercase hex SHA-256 in `sessions.token_hash`, shared seamlessly across LiveView (`/session/*`) and `/api/*`.
- **Real-time PubSub**: All domain contexts broadcast `{:user_event, event}` via `PersonalFinancial.Events` to `"user:#{user_id}"` so `/api/*` mutations from mobile apps live-update open LiveView dashboards.
- **Error envelope**: Every non-2xx API response returns `{"errorCode", "errorMessage", "errorDetails"}`.

## Commands

```bash
# First-time setup (deps, DB migrations, Tailwind + esbuild binaries & build)
mix setup

# Compile warning-free & run ExUnit + LiveView + PubSub test suite
mix assets.build
mix compile --warnings-as-errors
mix test --warnings-as-errors

# Regenerate committed OpenAPI 3 spec (45 paths / 76 operations)
mix run --no-start -e 'PersonalFinancial.Release.openapi_json()' > openapi.json

# Run locally on :4000
mix phx.server

# Deploy to Fly.io production (wanaka-personal-financial-phx -> finance.wanaka.com.ar)
../scripts/deploy-phoenix-fly.sh deploy
../scripts/deploy-phoenix-fly.sh status
../scripts/deploy-phoenix-fly.sh logs
../scripts/deploy-phoenix-fly.sh cli 'PersonalFinancial.Release.invite_list()'
```

## Migration Complete (Phases 1–6)

- **Phase 1**: Project scaffold, Repo (`ecto_schema_migrations`), baseline + Oban v14 migrations, Security/CSRF/RateLimit/SessionAuth/InvestorProfileGate plugs, Health, Auth & Account lifecycle, Profile, Preferences, Investor Profile, Oban workers, Release CLI, Fly.io packaging.
- **Phase 2**: Holdings & Valuations, Daily Expenses, Live & Historical FX (`Fx.Cache` GenServer + Oban `FxSnapshotWorker`), Net Worth aggregation.
- **Phase 3**: Shopping Lists/Stores/Products & Cross-Store Price Comparison, Behavioral Nudges & North Star Goal, Equity Technical Insights & Claude AI Summaries, full 45-path OpenAPI `v1.0.0`.
- **Phase 4**: Core Phoenix LiveView Web UI (Tailwind v4 + esbuild, shared session auth, SVG charts, Home, Auth, Overview, Assets/Debts, Holding Detail, Expenses).
- **Phase 5**: Full Phoenix LiveView Web UI (Shopping, Shopping Detail, Nudges, Investor Profile & Equity Insights, Profile & Account Settings) + per-user Phoenix PubSub real-time updates + custom domain `finance.wanaka.com.ar` on Cloudflare.
- **Phase 6**: Production cutover & cleanup — retired Haskell/React & GCP Cloud Run, removed SPA bundling from Phoenix Docker image, updated all root scripts (`dev-stack.sh`, `deploy-phoenix-fly.sh`, `test-endpoints.sh`, OpenAPI client generators) and monorepo docs.
