# Wanaka Equity Intelligence (`equity_dashboard_phoenix/`)

Standalone **Elixir 1.20 / Phoenix 1.8 LiveView** application focused exclusively on **Stock & Equity Portfolio Intelligence, Interactive Candlestick/Technical Charts, Company Fundamentals & SEC EDGAR Filings, and Multi-Tool Agentic AI Research (Anthropic Claude, Google Gemini, Antigravity)**.

## Architecture & Shared Database Rules

- **Shared PostgreSQL Database**: Connects directly to the same PostgreSQL / Supabase database as `personal_financial_phoenix` (`users`, `sessions`, `profiles`, `preferences`, `investor_profiles`, `assets`, `valuations`, `fx_rate_snapshots`).
- **Isolated Migrations**: Configures `migration_source: "equity_dashboard_schema_migrations"` so migrations never collide with `personal_financial_phoenix`'s `ecto_schema_migrations`. Only additive tables (`equity_trades`, `equity_watchlist_items`, `equity_research_reports`) are owned by this project; never alter or drop shared Wanaka tables from here.
- **Shared Auth & Investor Profile**:
  - Uses the exact `Bcrypt` password check and SHA-256 `wanaka_session` cookie format from `personal_financial_phoenix`.
  - Recording Buy/Sell trades or syncing live quotes enforces the annual Investor Profile review gate (`InvestorProfiles.check_standing/1`), and retaking the assessment on `/investor-profile` writes directly to shared `investor_profiles`.
- **Buy/Sell Sync**:
  - `Portfolio.record_buy/2` atomically creates/increments `assets.quantity`, appends a `valuations` row, and logs `equity_trades`.
  - `Portfolio.record_sell/2` decrements `assets.quantity` (deleting the `assets` row on full closeout while preserving `equity_trades` realized P&L history) and appends a `valuations` row.
- **Market Data & Company Research (`lib/equity_dashboard/market_data/`)**:
  - `YahooChart`: OHLCV bars (`5d/15m` through `5y/1wk`), live quotes, ticker search, `query1`/`query2` fallback, honest User-Agent (`WanakaEquityIntelligence/1.0`), sub-unit currency normalization (`GBp`/`GBX`, `ILa`, `ZAc`).
  - `YahooFundamentals`: Crumb-free primary path via `/ws/fundamentals-timeseries` + `/v1/finance/search` + chart metadata (avoids Yahoo `/v1/test/getcrumb` HTTP 429), plus optional `quoteSummary` parser.
  - `SecEdgar`: Official SEC EDGAR ticker→CIK lookup, recent `10-K`/`10-Q`/`8-K`/`20-F`/`6-K` filings, and multi-year GAAP XBRL financials; gracefully returns `available: false` for non-US tickers (`SAN.MC`, `YPFD.BA`).
  - `CompanyNews`: Merges Yahoo Finance news + Google News RSS.
  - `Technicals`: Full aligned time-series arrays (`SMA 20/50/200`, Bollinger Bands, Wilder `RSI(14)`, `MACD(12,26,9)`, `ATR(14)`), automated swing Support/Resistance levels, and `-7..+7` composite score.
- **Agentic AI Research Engine (`lib/equity_dashboard/agent/`)**:
  - 6 deterministic research tools (`Tools`) + `AnthropicAgent` (multi-turn `tool_use` + native `web_search_20250305`) + `GeminiAgent` (multi-turn `generateContent` function calling + Interactions API for `gemini-4-*` & Antigravity) + `Runner` (streams `{:agent_step, ...}` live to LiveView and persists structured JSON memos in `equity_research_reports`).
- **Interactive Charts (`assets/vendor/lightweight-charts.mjs`, `assets/js/charts_hook.js`, `ChartComponents`)**:
  - Vendored TradingView `lightweight-charts` v5.0.8 standalone ESM (zero Node.js runtime in Docker builds).
  - `EquityCandleChart` LiveView hook renders candlesticks, volume, toggleable SMA/Bollinger/S-R/Cost-Basis/Buy-Sell markers, and synchronized `RSI(14)` & `MACD` sub-panes with light/dark mode sync.

## Local Development & Verification

```bash
# Start alongside personal_financial_phoenix (:4000) on http://localhost:4001
scripts/dev-stack.sh start equities   # or: scripts/dev-stack.sh start all

# Or directly inside equity_dashboard_phoenix/
(cd equity_dashboard_phoenix && mix assets.build && mix compile --warnings-as-errors && MIX_ENV=prod mix compile --warnings-as-errors && mix test --warnings-as-errors)
```

## Fly.io Deployment (`wanaka-equity-dashboard-phx`)

```bash
scripts/deploy-equities-fly.sh setup   # create Fly app, stage SECRET_KEY_BASE & check DATABASE_URL
scripts/deploy-equities-fly.sh deploy  # build release, run /app/bin/migrate, deploy to Fly.io
scripts/deploy-equities-fly.sh status  # inspect status & /api/health
scripts/deploy-equities-fly.sh logs    # tail live logs
```
