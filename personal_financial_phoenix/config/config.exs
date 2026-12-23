import Config

config :personal_financial,
  ecto_repos: [PersonalFinancial.Repo],
  generators: [timestamp_type: :utc_datetime_usec, binary_id: true]

# Isolate Ecto's migration tracking table from the existing Haskell backend's
# `schema_migrations` table so both apps can safely share PostgreSQL.
config :personal_financial, PersonalFinancial.Repo,
  migration_source: "ecto_schema_migrations"

config :personal_financial, PersonalFinancialWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [json: PersonalFinancialWeb.ErrorJSON, html: PersonalFinancialWeb.ErrorHTML],
    layout: false
  ],
  pubsub_server: PersonalFinancial.PubSub,
  live_view: [signing_salt: "wanaka_lv_salt"]

config :esbuild,
  version: "0.25.0",
  personal_financial: [
    args: ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/lv-assets --external:/fonts/* --external:/images/*),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => Path.expand("../deps", __DIR__)}
  ]

config :tailwind,
  version: "4.1.4",
  personal_financial: [
    args: ~w(--input=assets/css/app.css --output=priv/static/lv-assets/app.css),
    cd: Path.expand("..", __DIR__)
  ]

config :personal_financial, Oban,
  engine: Oban.Engines.Basic,
  repo: PersonalFinancial.Repo,
  notifier: Oban.Notifiers.PG,
  queues: [default: 5, mailers: 5, fx: 2, equities: 1],
  plugins: [
    {Oban.Plugins.Pruner, max_age: 60 * 60 * 24 * 7},
    {Oban.Plugins.Cron,
     crontab: [
       {"0 * * * *", PersonalFinancial.Workers.SessionCleanupWorker},
       {"15 0 * * *", PersonalFinancial.Workers.FxSnapshotWorker},
       {"@reboot", PersonalFinancial.Workers.FxSnapshotWorker, args: %{trigger: "reboot"}},
       {"30 22 * * *", PersonalFinancial.Workers.EquityValuationWorker},
       {"@reboot", PersonalFinancial.Workers.EquityValuationWorker, args: %{trigger: "reboot"}}
     ]}
  ]

# Runtime-overridable application defaults matching personal_financial_backend/application.conf.example
config :personal_financial, :session,
  ttl_minutes: 60,
  remember_days: 30,
  secure_cookie: false,
  sliding_expiry: true,
  cleanup_interval_seconds: 3600

config :personal_financial, :auth,
  registration_mode: :invite,
  require_email_verification: false,
  verify_token_ttl_seconds: 24 * 60 * 60,
  reset_token_ttl_seconds: 60 * 60,
  delete_token_ttl_seconds: 5 * 60

config :personal_financial, :security,
  allowed_origins: []

config :personal_financial, :rate_limit,
  enabled: true,
  auth_window_seconds: 900,
  login_ip_max: 30,
  login_account_max: 10,
  register_ip_max: 10,
  password_reset_ip_max: 5,
  verify_email_ip_max: 15

config :personal_financial, :email,
  provider: :log,
  from: "Wanaka Personal Financial <no-reply@localhost>",
  app_base_url: "http://localhost:4000",
  timeout_seconds: 10,
  resend_api_key: nil,
  postmark_server_token: nil

config :personal_financial, :fx,
  provider: :auto,
  cache_ttl_seconds: 3600,
  retry_backoff_seconds: 60,
  timeout_seconds: 8,
  historical_backfill: true,
  max_backfill_per_request: 10

config :personal_financial, :equity,
  period: "6mo",
  interval: "1d",
  cache_ttl_seconds: 1800,
  stale_cache_ttl_seconds: 86_400,
  max_concurrency: 4,
  providers: [:yahoo, :twelvedata, :eodhd],
  provider_429_cooldown_seconds: 60,
  ai_enabled: true,
  ai_provider: :anthropic,
  ai_model: "claude-sonnet-5-5",
  gemini_model: "gemini-4-hydrogen",
  antigravity_agent: "antigravity-preview-09-2026",
  antigravity_model: "gemini-4-hydrogen",
  ai_quota_hourly: 15,
  ai_quota_daily: 50,
  anthropic_api_key: nil,
  gemini_api_key: nil,
  twelvedata_api_key: nil,
  eodhd_api_key: nil

config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

config :phoenix, :json_library, Jason

import_config "#{config_env()}.exs"
