import Config

parse_bool = fn env_key, default ->
  case System.get_env(env_key) do
    nil -> default
    "" -> default
    val -> String.downcase(String.trim(val)) in ["true", "1", "yes"]
  end
end

parse_int = fn env_key, default ->
  case System.get_env(env_key) do
    nil ->
      default

    "" ->
      default

    val ->
      case Integer.parse(String.trim(val)) do
        {n, ""} -> n
        _ -> default
      end
  end
end

if System.get_env("PHX_SERVER") do
  config :equity_dashboard, EquityDashboardWeb.Endpoint, server: true
end

if config_env() != :test do
  session_defaults = Application.get_env(:equity_dashboard, :session, [])
  ai_defaults = Application.get_env(:equity_dashboard, :ai, [])
  links_defaults = Application.get_env(:equity_dashboard, :links, [])

  cookie_domain =
    case System.get_env("SESSION_COOKIE_DOMAIN") do
      nil -> Keyword.get(session_defaults, :cookie_domain)
      "" -> Keyword.get(session_defaults, :cookie_domain)
      v -> String.trim(v)
    end

  config :equity_dashboard, :session,
    ttl_minutes: parse_int.("SESSION_TTL_MINUTES", Keyword.get(session_defaults, :ttl_minutes, 60)),
    remember_days: parse_int.("SESSION_REMEMBER_DAYS", Keyword.get(session_defaults, :remember_days, 30)),
    secure_cookie: parse_bool.("SESSION_SECURE_COOKIE", Keyword.get(session_defaults, :secure_cookie, config_env() == :prod)),
    sliding_expiry: parse_bool.("SESSION_SLIDING_EXPIRY", Keyword.get(session_defaults, :sliding_expiry, true)),
    cookie_domain: cookie_domain

  config :equity_dashboard, :ai,
    anthropic_api_key: System.get_env("ANTHROPIC_API_KEY"),
    anthropic_model: System.get_env("EQUITY_AI_MODEL") || Keyword.get(ai_defaults, :anthropic_model),
    gemini_api_key: System.get_env("GEMINI_API_KEY"),
    gemini_model: System.get_env("GEMINI_AI_MODEL") || Keyword.get(ai_defaults, :gemini_model),
    antigravity_agent: System.get_env("EQUITY_ANTIGRAVITY_AGENT") || Keyword.get(ai_defaults, :antigravity_agent),
    antigravity_model: System.get_env("EQUITY_ANTIGRAVITY_MODEL"),
    default_provider: System.get_env("EQUITY_AI_PROVIDER") || Keyword.get(ai_defaults, :default_provider, "anthropic")

  config :equity_dashboard, :links,
    personal_financial_url:
      System.get_env("PERSONAL_FINANCIAL_URL") || Keyword.get(links_defaults, :personal_financial_url)

  if db_url = System.get_env("DATABASE_URL") do
    ssl_mode = String.downcase(System.get_env("PGSSLMODE") || if(config_env() == :prod, do: "require", else: "disable"))
    ssl_opts = if ssl_mode in ["require", "verify-ca", "verify-full"], do: [verify: :verify_none], else: false

    config :equity_dashboard, EquityDashboard.Repo,
      url: db_url,
      pool_size: parse_int.("DB_POOL_SIZE", 5),
      ssl: ssl_opts,
      prepare: :unnamed
  end
end

if config_env() == :prod do
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise "environment variable SECRET_KEY_BASE is missing"

  host = System.get_env("PHX_HOST") || "equities.wanaka.com.ar"
  port = parse_int.("PORT", 8080)

  config :equity_dashboard, EquityDashboardWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [ip: {0, 0, 0, 0}, port: port],
    secret_key_base: secret_key_base
end
