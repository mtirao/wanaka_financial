import Config

config :equity_dashboard, EquityDashboard.Repo,
  username: System.get_env("PGUSER") || System.get_env("USER") || "postgres",
  password: System.get_env("PGPASSWORD") || "",
  hostname: System.get_env("PGHOST") || "localhost",
  port: String.to_integer(System.get_env("PGPORT") || "5432"),
  database: "wanaka_equity_dashboard_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2

config :equity_dashboard, EquityDashboardWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4003],
  secret_key_base: "test_secret_key_base_wanaka_equity_dashboard_phoenix_local_only_64bytes_min",
  server: false

config :bcrypt_elixir, :log_rounds, 4

config :equity_dashboard, :fx,
  provider: :static,
  cache_ttl_seconds: 3600,
  timeout_seconds: 2

config :equity_dashboard, :market_data,
  auto_fetch_on_mount: false

config :logger, level: :warning
config :phoenix, :plug_init_mode, :runtime
