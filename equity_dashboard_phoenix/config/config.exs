import Config

config :equity_dashboard,
  ecto_repos: [EquityDashboard.Repo],
  generators: [timestamp_type: :utc_datetime_usec, binary_id: true]

# Isolate Equity Dashboard migrations from personal_financial_phoenix's
# `ecto_schema_migrations` so both apps safely share the same PostgreSQL DB.
config :equity_dashboard, EquityDashboard.Repo,
  migration_source: "equity_dashboard_schema_migrations"

config :equity_dashboard, EquityDashboardWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [json: EquityDashboardWeb.ErrorJSON, html: EquityDashboardWeb.ErrorHTML],
    layout: false
  ],
  pubsub_server: EquityDashboard.PubSub,
  live_view: [signing_salt: "wanaka_eq_lv_salt"]

config :esbuild,
  version: "0.25.0",
  equity_dashboard: [
    args: ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/lv-assets --external:/fonts/* --external:/images/*),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => Path.expand("../deps", __DIR__)}
  ]

config :tailwind,
  version: "4.1.4",
  equity_dashboard: [
    args: ~w(--input=assets/css/app.css --output=priv/static/lv-assets/app.css),
    cd: Path.expand("..", __DIR__)
  ]

config :equity_dashboard, :session,
  ttl_minutes: 60,
  remember_days: 30,
  secure_cookie: false,
  sliding_expiry: true,
  cookie_domain: nil

config :equity_dashboard, :fx,
  provider: :auto,
  cache_ttl_seconds: 3600,
  timeout_seconds: 8

config :equity_dashboard, :ai,
  anthropic_api_key: nil,
  anthropic_model: "claude-sonnet-4-6",
  gemini_api_key: nil,
  gemini_model: "gemini-2.5-pro",
  antigravity_agent: "antigravity-preview-09-2026",
  antigravity_model: nil,
  default_provider: "anthropic"

config :equity_dashboard, :links,
  personal_financial_url: "http://localhost:4000"

config :phoenix, :json_library, Jason

import_config "#{config_env()}.exs"
