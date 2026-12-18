# Personal Financial — Frontend

Personal finance web app (track balances, spending, budgets, savings). This repo is the **React SPA only**. It talks to a single backend, **wanaka_personal_financial** (Haskell monolith), through a cookie session; the SPA never stores auth tokens.

```
SPA (Vite :5173) --/api proxy--> personal_financial_backend (Haskell, :4000) --> PostgreSQL
                                 ../personal_financial_backend                    wanaka_personal_financial
```

The backend does sign-in and sessions, profile, assets/debts/valuations, expenses, preferences, FX (**sample** rates), net worth, shopping lists, behavioral nudges, equity insights, and the investor profile (risk assessment). Its own CLAUDE.md is the reference for its internals. It replaced (2026-12) the microservice chain wanaka_bff (Elixir) → wanaka_authentication / wanaka_profiles / wanaka_financial, and absorbed wanaka_investor_profile; those repos are retired, and `../scripts/migrate_from_microservices.sh` (at repo root) imports their data.

A native Apple client (iOS / iPadOS / macOS) lives in `../personal_financial_ios` (SwiftUI, same `/api` contracts).

The in-browser mock (below) is still the default in `npm run dev`.

## Stack

| Concern | Choice |
| --- | --- |
| Build / dev server | Vite 8 (`@vitejs/plugin-react`) |
| Language | TypeScript 7 (strict-ish, `verbatimModuleSyntax` → use `import type`) |
| UI | React 19 |
| Routing | `react-router-dom` v7 (data router: `createBrowserRouter`) |
| Server state / API calls | `@tanstack/react-query` v5 + `axios` |
| Forms & validation | `react-hook-form` + `zod` v4 + `@hookform/resolvers` |
| Styling | Tailwind CSS v4 via `@tailwindcss/vite` (config lives in `src/index.css` `@theme`) |
| Icons | `lucide-react` |
| Class helpers | `clsx` + `tailwind-merge` → `cn()` in `src/lib/cn.ts` |
| Lint | `oxlint` |

## Commands

```bash
npm run dev       # dev server (http://localhost:5173), proxies /api → backend (:4000)
npm run build     # tsc -b && vite build
npm run lint      # oxlint
npm run preview   # serve the production build
```

Always run `npm run build` and `npm run lint` after changes.

### Whole local stack: `../scripts/dev-stack.sh`

Starts/stops the backend (`backend`, :4000) and this app (`web`, :5173) in order from the monorepo root (`scripts/dev-stack.sh` when run from the root):

```bash
../scripts/dev-stack.sh start            # preflight (Postgres, backend application.conf, wanaka_personal_financial DB,
                                         # warns if it has no users), stack build (no-op when current), start, wait for health
../scripts/dev-stack.sh status           # port, pid, managed?, health
../scripts/dev-stack.sh restart backend  # one or more services; --no-build skips the build step
../scripts/dev-stack.sh logs [svc]       # follow logs (../.dev-stack/logs/)
../scripts/dev-stack.sh stop             # stops what it started (whole process groups)
```

`--force` also stops/replaces processes on those ports that the script didn't start (e.g. servers launched by hand). `WANAKA_DB` names the backend's database for the preflight (default `wanaka_personal_financial`). npm shortcuts: `npm run stack:start|stop|restart|status` and `npm run deploy:gcp`. State (logs, pids) is in `../.dev-stack/` at the repo root (git-ignored). If an older version of the script left the retired services (auth, profiles, financial, bff) running, start/restart/stop shut them down.

## Project structure

```
src/
  main.tsx                 # React root + QueryClientProvider
  App.tsx                  # Router: HomePage(/); GuestOnly(/login); RequireAuth → AppLayout(/overview, /assets, /debts, /expenses, /shopping, /nudges, /investor-profile, /profile, detail pages)
  index.css                # Tailwind import + theme tokens (brand colors, Inter font, animations)
  vite-env.d.ts            # Typed env vars
  lib/
    http.ts                # axios instance (baseURL /api, withCredentials), ApiError, request() helper
    mock.ts                # isMockApi switch, mockDelay, newId — shared by all mock APIs
    format.ts              # formatMoney / formatPercent / formatDate / todayIso / monthsAgoIso (dates are YYYY-MM-DD, local)
    cn.ts                  # className merge helper
  hooks/
    useElementWidth.ts     # ResizeObserver width, for responsive SVG charts
  components/
    AppLayout.tsx          # Authenticated shell: sticky top bar, nav (Overview/Assets/Debts/Expenses/Investing), avatar, sign out
    Logo.tsx
    charts/                # LineChart (money over time), BarChart (per-day columns), ticks.ts (see "Charts")
    ui/                    # Primitives: Button, TextField, SelectField, Dialog (native <dialog>),
                           # ConfirmDialog, Alert, Card, PageStates (PageLoader/ErrorState/EmptyState)
  features/
    auth/                  # api, mockApi, hooks, guards, schema, LoginPage
    assets/                # assets AND debts: types, categories (+ KIND_TEXT wording), schema, api,
                           # mockApi, hooks, HoldingsPage, AssetDetailPage, components/ (dialogs, badges)
    net-worth/             # api (+ contract), mockApi (aggregation), hooks, OverviewPage
    expenses/              # daily spending: types, categories, schema, month helpers, api, mockApi,
                           # hooks, ExpensesPage, components/ExpenseDialog (add/edit/delete)
    fx/                    # exchange rates: api (+ convert()), hooks
    preferences/           # user preferences (base currency): api, hooks, BaseCurrencySelect
    profile/               # user profile (/profile): api, schema, hooks (useProfile, useSaveProfile,
                           # displayName), ProfilePage, ProfileDialog (create / edit form)
    investor-profile/      # risk assessment (/investor-profile): types, meta (labels), schema, api, mockStore
                           # (+ mock gate), scoring (mock only), policy (yearly-review rule), gate (context),
                           # hooks, InvestorProfilePage, components/AssessmentDialog, components/InvestorProfileGate
```

Conventions:
- Feature code goes in `src/features/<feature>/` (api, hooks, components, schemas together). Generic UI goes in `src/components/ui/`.
- Every feature `api.ts` defines an interface + the HTTP client (`http*Api`) + exports `isMockApi ? mock : http`. The backend contract is written as a comment at the top of each `api.ts` — keep it in sync with this file and with the backend's CLAUDE.md.
- Use the `@/` path alias for imports from `src`.
- All backend calls go through `http` / `request()` from `src/lib/http.ts` and are wrapped in React Query hooks (`useQuery` / `useMutation`). No `fetch` in components.
- Forms: `react-hook-form` + a `zod` schema; show field errors via `TextField`'s `error` prop.
- Design language: clean, modern, rounded-xl, emerald→sky gradient brand (`brand-*` colors), dark-mode aware (`dark:` variants via `prefers-color-scheme`).
- Money is always shown with its currency via `formatMoney`; calendar dates are `YYYY-MM-DD` strings parsed as local dates (`parseIsoDate`), never `new Date('YYYY-MM-DD')` (UTC shift).

## Auth model

Server-side sessions: the backend checks the password (bcrypt) and sets an httpOnly `wanaka_session` cookie (`SameSite=Lax`) holding a random token; its database stores only the token's hash. There are no JWTs. The SPA only knows "who am I" through `GET /auth/me`.

Contract (paths relative to `VITE_API_BASE_URL`, default `/api`):

| Method | Path | Body | Response |
| --- | --- | --- | --- |
| POST | `/auth/login` | `{ username, password, rememberMe }` | `200 { user }` + cookie; `401 INVALID_CREDENTIALS`; `403 ACCOUNT_DISABLED`; `400` bad body |
| GET | `/auth/me` | — | `200 { user }`, `401` if no session |
| POST | `/auth/logout` | — | `200 { ok: true }`, ends the session and clears the cookie |

- `username` is matched case-insensitively (an email or a plain name — the login field accepts both). There's no sign-up: users are created with the backend CLI (`stack exec wanaka-personal-financial-backend -- user add <username>`).
- `user` is `{ id, username }`. `toUser()` in `src/features/auth/api.ts` maps it to the app's `User = { id, email, name }` (email = username when it contains `@`; name = username, or the part before `@`).
- Errors: every backend error is `{ errorCode, errorMessage, errorDetails }`; `toApiError` reads `errorMessage` (and `message` for other servers). Login shows "Incorrect username or password" for 401 and a "service unavailable" message for 5xx / no response.
- `rememberMe: true` → persistent cookie (30 days); otherwise a browser-session cookie and a 60-minute server-side expiry (both configurable in the backend). Expiry is fixed, not sliding.

Flow: `useCurrentUser()` (React Query key `['auth','me']`) drives `RequireAuth` / `GuestOnly` guards. Login sets that query's data; logout clears the whole query cache. After login the user is sent back to the page they originally requested.

## Profile

`Profile = { firstname, lastname, email, cellphone, phone, gender, address, city }` (empty string = not set). One profile per signed-in user:

| Method | Path | Body | Response |
| --- | --- | --- | --- |
| GET | `/profile` | — | `200 Profile`, `404 PROFILE_NOT_FOUND` (no profile yet) |
| POST | `/profile` | `Profile` (all 8 fields) | `204` created, `409 PROFILE_ALREADY_EXISTS` |
| PUT | `/profile` | `Profile` (all 8 fields) | `204` updated, `404` if none |

All writes: `400 INVALID_REQUEST_BODY` (missing/non-string field), `422 VALIDATION_FAILED` (a field over 200 characters). All: `401` (see below).

- `404` on GET → `null` ("No profile yet" + **Create profile**); the session stays valid.
- `ProfileDialog` creates (POST, email prefilled from the account) or edits (PUT). Validation (`schema.ts`): first/last name required; email empty or valid; phones digits/spaces/`+()-`; length caps. Gender is a select (Female / Male / Non-binary / Prefer not to say / Not set) that keeps any other stored value. Unset fields are sent as `""`.
- Any other error (e.g. 5xx): the header falls back to the username and `/profile` shows the message with "Try again". `useProfile` retries only network failures, never HTTP errors.
- `useSaveProfile(mode)`: on success sets `['profile']` to the saved data and refetches; on 409/404 refetches (created/deleted elsewhere) and shows a message; on 401 signs out.
- `401 UNAUTHORIZED` (no session or it expired) → `useProfile` sets `['auth','me']` to `null`, so the guards send the user to /login.
- Query key `['profile']`, enabled only while signed in; cleared on logout with the rest of the cache.
- Used by the header (name + initials, links to `/profile`) and `ProfilePage` (details, account id, create/edit). It follows the **auth** mock switch (`isMockAuth`), since the real profile needs the real session; the mock profile (`pf.mock.profile`) starts empty.

## Assets & debts

Users record what they **own** (cash, bank account, stocks & equity, crypto, retirement fund, real estate, vehicle, other) and what they **owe** (mortgage, car loan, personal loan, credit card, student loan, other debt), each with a **dated value history**.

Both are the same entity (`Asset` in `src/features/assets/types.ts`) with `kind: 'asset' | 'liability'`. UI wording per kind ("asset/value" vs "debt/balance", list path) lives in `KIND_TEXT` (`categories.ts`). Categories are partitioned by kind (`CATEGORIES_BY_KIND`).

Domain rules:
- Liability values are **positive amounts owed**. Net worth = assets − debts − expenses.
- Each item has a fixed `currency` (set at creation, not editable — its history is in that currency).
- Values are `Valuation`s: `{ value, valuedAt (YYYY-MM-DD), note }`. History is append-only; updating a value = adding a valuation. Backdating is allowed; future dates are not.
- At most **one valuation per item per date** (the backend returns 409 on duplicates).
- The **current value** is the valuation with the latest `valuedAt` (not the most recently created). The backend returns it denormalized on `Asset` as `currentValue` / `currentValueDate`, plus `previousValue` for the change badge.
- An item always has ≥ 1 valuation (creating one creates the first valuation; deleting the last → 409). Deleting an item deletes its history.
- Change badges: up is good for assets, **down is good for debts** (`ChangeBadge positiveIsGood`).

Backend contract (also `PUT` updates and `?kind=asset|liability` filtering; validation errors are `422 VALIDATION_FAILED` with per-field messages):

| Method | Path | Body | Response |
| --- | --- | --- | --- |
| GET | `/assets` | — | `200 Asset[]` (both kinds; client filters) |
| POST | `/assets` | `{ kind, name, category, currency, notes, value, valuedAt }` | `201 Asset` (also creates first valuation) |
| GET | `/assets/:id` | — | `200 Asset`, `404` |
| PATCH | `/assets/:id` | `{ name, category, notes }` | `200 Asset` |
| DELETE | `/assets/:id` | — | `204` |
| GET | `/assets/:id/valuations` | — | `200 Valuation[]`, newest `valuedAt` first |
| POST | `/assets/:id/valuations` | `{ value, valuedAt, note }` | `201 Valuation`, `409` if date already recorded |
| DELETE | `/assets/:id/valuations/:valuationId` | — | `204`, `409` if it's the only one |

React Query keys: `['assets']` (one list for both kinds, `useAssetsOfKind` filters via `select`), `['assets', id]`, `['assets', id, 'valuations']`. Every asset mutation invalidates `['assets']` **and** `['net-worth']`.

## Base currency & exchange rates

- The user's **base currency** is a preference (`GET/PUT /preferences` → `{ baseCurrency }`, default `USD`), changed with `BaseCurrencySelect` (optimistic update). All totals are converted into it.
- Rates: `GET /fx/rates?base=USD` → `{ base, asOf, source, rates }` where `rates[X]` = units of X per 1 base. `convert(amount, from, fx)` in `src/features/fx/api.ts`; returns `null` when no rate → the item is excluded from totals and the UI says so.
- The backend owns the rate provider (today **fixed sample rates**, `Fx.perUsd`; an unknown base gets `{}`). The mock uses its own sample rates (`SAMPLE_PER_USD`) — neither is real market data.
- Known simplification: historical values are converted with **today's** rates.

## Expenses

Day-to-day spending (supermarket, eating out, transportation, entertainment, gym & sports, rent & home, bills & utilities, health, shopping, education, travel, other — `EXPENSE_CATEGORIES` / `EXPENSE_CATEGORY_META`).

- `Expense = { id, date (YYYY-MM-DD), amount (> 0), currency, category, description | null, createdAt, updatedAt }`. Each expense has its own currency; totals are converted to the base currency with today's rates (missing rate → excluded and flagged).
- Independent from assets/debts: logging an expense does **not** change any account balance or net worth (yet).
- The page shows one calendar month (`?month=YYYY-MM`, no future months). It fetches the previous month too, to compare: the current month is compared with the **same days** of last month, a past month with the whole previous month. A rise in spending is shown as bad (`positiveIsGood={false}`).

Backend contract (also `GET /expenses/:id` and `PUT`):

| Method | Path | Body | Response |
| --- | --- | --- | --- |
| GET | `/expenses?from=YYYY-MM-DD&to=YYYY-MM-DD` | — | `200 Expense[]` (inclusive range, newest date first) |
| POST | `/expenses` | `{ date, amount, currency, category, description }` | `201 Expense` |
| PATCH | `/expenses/:id` | same as POST | `200 Expense`, `404` |
| DELETE | `/expenses/:id` | — | `204`, `404` |

React Query keys: `['expenses', from, to]`; mutations invalidate `['expenses']`.

## Net worth

`GET /net-worth?currency=USD` → `NetWorthSummary` (`src/features/net-worth/api.ts`): totals for assets / liabilities / expenses / net worth (`assets − liabilities − expenses`), counts, `byCategory`, `history` (one point per date on which any valuation or expense exists; each holding counts at its latest valuation on or before that date, 0 before its first, and expenses accumulate through that date), `missingRates`, and FX info. The backend computes it (`NetWorth.summarize`) so the client doesn't fetch every item's history. Query key `['net-worth', currency]`.

## Investor profile

A short risk assessment: the user answers about **financial capacity** (`timeHorizonYears` 1–60, `emergencyFundMonths` 0–120, `investableAmount` > 0, `monthlyContribution` ≥ 0, `currency`) and **risk tolerance** (`experienceLevel` beginner|intermediate|advanced, `maxAcceptableLossPct` 0–100, `marketDropReaction` sell_everything|sell_some|hold|buy_more, `esgPreference`). The backend scores it and stores one profile per user (retaking overwrites it, `createdAt` is kept).

| Method | Path | Body | Response |
| --- | --- | --- | --- |
| GET | `/investor-profile` | — | `200 InvestorProfile`, `404 INVESTOR_PROFILE_NOT_FOUND` (not assessed yet → `null`) |
| PUT | `/investor-profile` | `{ capacity, tolerance }` | `200 InvestorProfile` (scored and saved); `422 VALIDATION_FAILED` with keys like `capacity.timeHorizonYears` |

`InvestorProfile = { capacity, tolerance, capacityScore, toleranceScore, riskScore, riskTier, targetAllocation: { equitiesPct, fixedIncomePct, alternativesPct, cashPct }, createdAt, updatedAt, reviewDueAt, reviewRequired }` (`updatedAt` = last assessment; `reviewDueAt` = one calendar year later; `reviewRequired` once it has passed).

Scoring (backend `InvestorScoring.evaluate`; `scoring.ts` is a copy used only by the mock): capacity = min(60, years×4) + min(40, months×6); tolerance = experience (10/25/40) + reaction (0/15/35/60), capped at 100; risk score = the **lower** of the two; tiers conservative / moderate / balanced / growth / aggressive from 0 / 20 / 40 / 60 / 80, each with a fixed target allocation. `maxAcceptableLossPct` and `esgPreference` are stored but don't affect the score (same as the original service). React Query key `['investor-profile']`; the assessment sets it on success. Follows `isMockApi`.

### The investor profile is required (yearly review)

The profile must be completed before recording anything, and retaken once a year:
- **Backend rule** (`InvestorProfilePolicy`, gate wired in its `Server.hs`): creating or editing assets/debts (`POST /assets`, `PUT|PATCH /assets/:id`), valuations (`POST`, `PUT|PATCH …/valuations/:id`) and expenses (`POST`, `PUT|PATCH /expenses/:id`) returns **`403 INVESTOR_PROFILE_REQUIRED`** (never assessed) or **`403 INVESTOR_PROFILE_EXPIRED`** (`errorDetails: { reviewDueAt }`, last assessment ≥ 1 year ago). Reads, deletes, `/profile`, `/preferences` and `PUT /investor-profile` are never blocked. The mock enforces the same rule (`mockStore.requireCurrentMockProfile`).
- **Standing** (`policy.ts` `standingOf`, hook `useInvestorProfileStanding`): `missing` | `expired` | `due-soon` (≤ `REVIEW_REMINDER_DAYS` = 30 days left) | `current` (+ `loading` / `unknown`).
- **UI**: `AppLayout` wraps pages in `InvestorProfileGateProvider` and shows `InvestorProfileBanner` (amber for missing/expired, neutral for due-soon; hidden on `/investor-profile`). "Add" actions call `useRequireInvestorProfile()(action)`: it waits for the profile, then runs the action or opens a "complete / review your investor profile first" dialog that links to `/investor-profile?assess=1` (opens the assessment). Guarded: add asset/debt (Holdings, Overview), update value and edit on the detail page, add expense. Editing an existing expense still opens its dialog (so it can be deleted); saving shows the server's 403 message.
- An interceptor in `main.tsx` refetches `['investor-profile']` on any 403 with one of those codes (e.g. it expired while the page was open). `ApiError.code` carries the backend's `errorCode`.
- `/investor-profile` shows "Up to date… next review by <date>", a due-soon note, or an expired alert with **Review now**.

## Pages

- `/` — **HomePage**: public product landing page describing Wanaka Personal Financial (features, workflow, security, multi-platform apps) with auth-aware CTAs to `/login` (or `/overview` when signed in).
- `/overview` — **OverviewPage**: net worth hero with change over the selected range (3M / 1Y / All; the range's first point carries forward the last value before the cutoff), net-worth line chart, assets & debts totals (link to lists), breakdown by category (thin single-hue bars), FX footnote, missing-rate warning. Empty state offers "Add an asset" / "Add a debt".
- `/assets`, `/debts` — **HoldingsPage(kind)**: total in base currency, count, last update; list sorted by converted value with own-currency value, "≈ base" hint for foreign currencies, "as of" date, change badge. Add dialog.
- `/expenses` — **ExpensesPage**: month switcher, spent so far (vs last month), daily average, top category, spending-per-day bar chart, breakdown by category, transactions grouped by day (click to edit/delete). Add dialog uses a tap-to-pick category grid.
- `/investor-profile` — **InvestorProfilePage** (nav "Investing"): "Take the assessment" empty state; result = tier + score with a tier meter, capacity / tolerance meters and which one limits the score, target allocation bars, the answers, "not financial advice" footnote. **Retake assessment** opens the dialog pre-filled.
- `/profile` — **ProfilePage**: name, email, location, contact details ("Not set" for empty fields), account (signed-in name, user id), **Edit profile**; "No profile yet" + **Create profile** on 404.
- `/assets/:assetId`, `/debts/:assetId` — **AssetDetailPage**: current value/balance + date + change, history chart (≥ 2 values), history table, update / edit / delete.

## Charts

`BarChart` (`src/components/charts/BarChart.tsx`): single-series columns for non-negative values, rounded 4px tops on the baseline, ≥ 2px gaps, full-column hover targets with tooltip, ←/→ keys. Same colors and grid as below; the transaction list is its table view.

`LineChart` (`src/components/charts/LineChart.tsx`) follows the dataviz rules: single series (no legend; the label names it), 2px line, 10% area wash, ≥ 8px markers with a 2px surface ring, recessive 1px grid, nice ticks (negative values supported, zero line emphasized), crosshair + tooltip snapping to the nearest date, ←/→ keyboard inspection, and every chart has a table/list of the same data next to it. Series color `brand-600` (light) / `brand-500` (dark) — validated against the white and `slate-900` card surfaces; don't use `brand-400` for marks in dark mode (fails the lightness band).

## Mock backend (in-browser)

`src/features/*/api.ts` pick a mock implementation of the same interface. Two switches in `src/lib/mock.ts`:
- `isMockApi` — data features (assets, expenses, preferences, fx, net worth). `VITE_USE_MOCK_API=true|false`; unset → **mock in `npm run dev`**, real backend in production builds.
- `isMockAuth` — login/session only. `VITE_USE_MOCK_AUTH=true|false`; unset → same as `isMockApi`. Set `VITE_USE_MOCK_AUTH=false` to sign in for real while data stays mocked.

Mock state lives in `localStorage`: `pf.mockSession`, `pf.mock.assets`, `pf.mock.preferences`, `pf.mock.expenses`, `pf.mock.profile`, `pf.mock.investorProfile` (not per user). A fresh mock has no investor profile, so adding data is blocked until the assessment is taken; to try the yearly review, move `updatedAt` in `pf.mock.investorProfile` back more than a year.
- Mock-auth demo credentials: `demo@example.com` / `password123`.
- Records saved before `kind` existed are read as `kind: 'asset'`.
- Reset mock data: `localStorage.removeItem('pf.mock.assets')` in the devtools console.

## Environment variables

Create `.env.local` (git-ignored) as needed:

```
BACKEND_URL=http://localhost:4000   # dev proxy target for /api (the default; the old name BFF_URL is still read)
VITE_API_BASE_URL=/api              # base path for axios
VITE_USE_MOCK_AUTH=false            # real login through the backend
VITE_USE_MOCK_API=false             # real data through the backend (defaults to mock in dev)
```

Restart `npm run dev` after changing `.env.local`.

### Running with the real backend

1. Once: create and set up the backend's database (`../personal_financial_backend`):
   ```bash
   createdb wanaka_personal_financial
   psql -d wanaka_personal_financial -f ../personal_financial_backend/db/schema.sql
   cp ../personal_financial_backend/application.conf.example ../personal_financial_backend/application.conf
   ../scripts/migrate_from_microservices.sh                 # optional: import users, profiles and data from the old DBs
   (cd ../personal_financial_backend && stack exec wanaka-personal-financial-backend -- user add <username>)
   ```
2. `../scripts/dev-stack.sh start` (or `npm run stack:start`), with the `.env.local` above. Check the backend: `curl -s localhost:4000/api/health`.

## Current state (2026-12-06)

Done:
- [x] Project scaffolded (Vite + React + TS), Tailwind v4 theme, `@/` alias, `/api` dev proxy
- [x] HTTP client with cookie credentials and normalized `ApiError`
- [x] Auth: HTTP client + mock, React Query hooks, route guards, modern login page
- [x] Single backend: wanaka_personal_financial (Haskell) replaced wanaka_bff + wanaka_authentication + wanaka_profiles + wanaka_financial (same `/api` contracts; bcrypt passwords; `rememberMe` honoured)
- [x] Real login (cookie session, email or username, friendly 401 / unavailable errors)
- [x] Assets, debts, valuations, expenses, preferences, net worth and FX from the backend; server validation messages shown per field (`toApiError`)
- [x] Global 401 handling: an axios interceptor (`main.tsx`) signs the user out on any data-call 401; `signOutLocally` / login drop every cached query so the next user never sees the previous user's data
- [x] Profile: header name/initials, `/profile` page, create / edit dialog with validation, session-expired handling
- [x] App shell (top bar, Overview / Assets / Debts nav, sign out; icon-only nav on phones)
- [x] Assets & debts: create / edit / delete, dated value history (add / delete valuations), lists, detail pages with chart + history table
- [x] Base currency preference + FX conversion (single combined total, "≈" hints, missing-rate handling)
- [x] Overview: net worth over time with range filter, totals, breakdown by category
- [x] Investor profile: wanaka_investor_profile merged into the backend (`/investor-profile`); assessment dialog, risk tier, scores, target allocation ("Investing" nav)
- [x] Expenses: log daily spending by category, monthly view with comparison, per-day chart, category breakdown, edit/delete
- [x] Investor profile required before recording data, reviewed yearly (backend 403 gate + banner, guarded "Add" actions, review status)

Next / not started:
- [ ] Real FX rates (the backend serves fixed sample rates) and historical rates for past net-worth points
- [ ] Rate limiting on sign-in (in the backend) before exposing it publicly
- [ ] Production deployment: serve the built SPA from the backend's origin (it has no CORS)
- [ ] Monthly budgets per expense category; recurring expenses (rent, gym membership)
- [ ] Optionally link expenses to an account (pay from a bank account / credit card → updates its balance)
- [ ] Income, to show savings rate (income − expenses)
- [ ] Forgot-password flow (link is a placeholder `#`)
- [ ] Sign-up flow (if needed)
- [ ] Testing setup (Vitest + Testing Library) — so far verified manually with a headless-browser walkthrough
- [ ] Code-splitting routes (build warns about a >500 kB chunk)
