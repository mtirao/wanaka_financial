import Config

config :equity_dashboard, EquityDashboard.Repo,
  username: System.get_env("PGUSER") || System.get_env("USER") || "postgres",
  password: System.get_env("PGPASSWORD") || "",
  hostname: System.get_env("PGHOST") || "localhost",
  port: String.to_integer(System.get_env("PGPORT") || "5432"),
  database: System.get_env("WANAKA_DB") || "wanaka_personal_financial",
  stacktrace: true,
  show_sensitive_data_on_connection_error: true,
  pool_size: 10

config :equity_dashboard, EquityDashboardWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: String.to_integer(System.get_env("PORT") || "4001")],
  check_origin: false,
  code_reloader: true,
  debug_errors: false,
  secret_key_base: "dev_secret_key_base_wanaka_equity_dashboard_phoenix_local_only_64bytes_min"

config :logger, :default_formatter, format: "[$level] $message\n"

config :phoenix, :stacktrace_depth, 20
config :phoenix, :plug_init_mode, :runtime
