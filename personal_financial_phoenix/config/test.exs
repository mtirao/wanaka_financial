import Config

config :personal_financial, PersonalFinancial.Repo,
  username: System.get_env("PGUSER") || System.get_env("USER") || "postgres",
  password: System.get_env("PGPASSWORD") || "",
  hostname: System.get_env("PGHOST") || "localhost",
  port: String.to_integer(System.get_env("PGPORT") || "5432"),
  database: "wanaka_personal_financial_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2

config :personal_financial, PersonalFinancialWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "test_secret_key_base_wanaka_personal_financial_phoenix_local_only_64bytes_minimum",
  server: false

# Fast bcrypt rounds in tests
config :bcrypt_elixir, :log_rounds, 4

# Manual Oban testing mode (no background queue processes during ExUnit)
config :personal_financial, Oban, testing: :manual

config :personal_financial, :email,
  provider: :test,
  from: "Wanaka Personal Financial <no-reply@test.local>",
  app_base_url: "https://test.wanaka.local",
  timeout_seconds: 5

config :personal_financial, :fx,
  provider: :static,
  cache_ttl_seconds: 3600,
  retry_backoff_seconds: 60,
  timeout_seconds: 2,
  historical_backfill: false,
  max_backfill_per_request: 0

config :logger, level: :warning

config :phoenix, :plug_init_mode, :runtime
