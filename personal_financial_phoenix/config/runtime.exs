import Config

# Helper parsers for runtime environment variables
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

parse_reg_mode = fn val ->
  case String.downcase(String.trim(val || "")) do
    "open" -> :open
    "closed" -> :closed
    _ -> :invite
  end
end

parse_email_provider = fn val ->
  case String.downcase(String.trim(val || "")) do
    "resend" -> :resend
    "postmark" -> :postmark
    _ -> :log
  end
end

if System.get_env("PHX_SERVER") do
  config :personal_financial, PersonalFinancialWeb.Endpoint, server: true
end

if config_env() != :test do
  session_defaults = Application.get_env(:personal_financial, :session, [])
  auth_defaults = Application.get_env(:personal_financial, :auth, [])
  rl_defaults = Application.get_env(:personal_financial, :rate_limit, [])
  email_defaults = Application.get_env(:personal_financial, :email, [])

  config :personal_financial, :session,
    ttl_minutes: parse_int.("SESSION_TTL_MINUTES", Keyword.get(session_defaults, :ttl_minutes, 60)),
    remember_days: parse_int.("SESSION_REMEMBER_DAYS", Keyword.get(session_defaults, :remember_days, 30)),
    secure_cookie: parse_bool.("SESSION_SECURE_COOKIE", Keyword.get(session_defaults, :secure_cookie, config_env() == :prod)),
    sliding_expiry: parse_bool.("SESSION_SLIDING_EXPIRY", Keyword.get(session_defaults, :sliding_expiry, true)),
    cleanup_interval_seconds:
      parse_int.("SESSION_CLEANUP_INTERVAL_SECONDS", Keyword.get(session_defaults, :cleanup_interval_seconds, 3600))

  registration_mode =
    case System.get_env("AUTH_REGISTRATION_MODE") do
      nil -> Keyword.get(auth_defaults, :registration_mode, :invite)
      "" -> Keyword.get(auth_defaults, :registration_mode, :invite)
      v -> parse_reg_mode.(v)
    end

  config :personal_financial, :auth,
    registration_mode: registration_mode,
    require_email_verification:
      parse_bool.("AUTH_REQUIRE_EMAIL_VERIFICATION", Keyword.get(auth_defaults, :require_email_verification, false)),
    verify_token_ttl_seconds: Keyword.get(auth_defaults, :verify_token_ttl_seconds, 24 * 60 * 60),
    reset_token_ttl_seconds: Keyword.get(auth_defaults, :reset_token_ttl_seconds, 60 * 60),
    delete_token_ttl_seconds: Keyword.get(auth_defaults, :delete_token_ttl_seconds, 5 * 60)

  allowed_origins =
    (System.get_env("SECURITY_ALLOWED_ORIGINS") || "")
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))

  config :personal_financial, :security, allowed_origins: allowed_origins

  config :personal_financial, :rate_limit,
    enabled: parse_bool.("RATE_LIMIT_ENABLED", Keyword.get(rl_defaults, :enabled, true)),
    auth_window_seconds: parse_int.("RATE_LIMIT_AUTH_WINDOW_SECONDS", Keyword.get(rl_defaults, :auth_window_seconds, 900)),
    login_ip_max: parse_int.("RATE_LIMIT_LOGIN_IP_MAX", Keyword.get(rl_defaults, :login_ip_max, 30)),
    login_account_max: parse_int.("RATE_LIMIT_LOGIN_ACCOUNT_MAX", Keyword.get(rl_defaults, :login_account_max, 10)),
    register_ip_max: parse_int.("RATE_LIMIT_REGISTER_IP_MAX", Keyword.get(rl_defaults, :register_ip_max, 10)),
    password_reset_ip_max: parse_int.("RATE_LIMIT_PASSWORD_RESET_IP_MAX", Keyword.get(rl_defaults, :password_reset_ip_max, 5)),
    verify_email_ip_max: parse_int.("RATE_LIMIT_VERIFY_EMAIL_IP_MAX", Keyword.get(rl_defaults, :verify_email_ip_max, 15))

  email_provider =
    case System.get_env("EMAIL_PROVIDER") do
      nil -> Keyword.get(email_defaults, :provider, :log)
      "" -> Keyword.get(email_defaults, :provider, :log)
      v -> parse_email_provider.(v)
    end

  config :personal_financial, :email,
    provider: email_provider,
    from: System.get_env("EMAIL_FROM") || Keyword.get(email_defaults, :from),
    app_base_url: System.get_env("APP_BASE_URL") || Keyword.get(email_defaults, :app_base_url),
    timeout_seconds: parse_int.("EMAIL_TIMEOUT_SECONDS", Keyword.get(email_defaults, :timeout_seconds, 10)),
    resend_api_key: System.get_env("RESEND_API_KEY"),
    postmark_server_token: System.get_env("POSTMARK_SERVER_TOKEN")

  fx_defaults = Application.get_env(:personal_financial, :fx, [])
  fx_provider_raw = System.get_env("FX_PROVIDER")
  fx_provider_url = System.get_env("FX_PROVIDER_URL")

  fx_provider =
    cond do
      is_binary(fx_provider_raw) and String.trim(fx_provider_raw) != "" ->
        PersonalFinancial.Fx.Client.parse_provider(fx_provider_raw, fx_provider_url)

      is_binary(fx_provider_url) and String.trim(fx_provider_url) != "" ->
        PersonalFinancial.Fx.Client.parse_provider("custom", fx_provider_url)

      true ->
        Keyword.get(fx_defaults, :provider, :auto)
    end

  config :personal_financial, :fx,
    provider: fx_provider,
    cache_ttl_seconds: parse_int.("FX_CACHE_TTL_SECONDS", Keyword.get(fx_defaults, :cache_ttl_seconds, 3600)),
    retry_backoff_seconds: parse_int.("FX_RETRY_BACKOFF_SECONDS", Keyword.get(fx_defaults, :retry_backoff_seconds, 60)),
    timeout_seconds: parse_int.("FX_TIMEOUT_SECONDS", Keyword.get(fx_defaults, :timeout_seconds, 8)),
    historical_backfill: parse_bool.("FX_HISTORICAL_BACKFILL", Keyword.get(fx_defaults, :historical_backfill, true)),
    max_backfill_per_request:
      parse_int.("FX_MAX_BACKFILL_PER_REQUEST", Keyword.get(fx_defaults, :max_backfill_per_request, 10))

  eq_defaults = Application.get_env(:personal_financial, :equity, [])

  eq_providers =
    case System.get_env("EQUITY_MARKET_DATA_PROVIDER") do
      v when is_binary(v) and v != "" -> PersonalFinancial.Equities.MarketData.parse_provider_order(v)
      _ -> Keyword.get(eq_defaults, :providers, [:yahoo, :twelvedata, :eodhd])
    end

  config :personal_financial, :equity,
    period: System.get_env("EQUITY_FETCH_PERIOD") || Keyword.get(eq_defaults, :period, "6mo"),
    interval: System.get_env("EQUITY_FETCH_INTERVAL") || Keyword.get(eq_defaults, :interval, "1d"),
    cache_ttl_seconds: parse_int.("EQUITY_CACHE_TTL_SECONDS", Keyword.get(eq_defaults, :cache_ttl_seconds, 1800)),
    stale_cache_ttl_seconds:
      parse_int.("EQUITY_STALE_CACHE_TTL_SECONDS", Keyword.get(eq_defaults, :stale_cache_ttl_seconds, 86_400)),
    max_concurrency: parse_int.("EQUITY_MAX_CONCURRENCY", Keyword.get(eq_defaults, :max_concurrency, 4)),
    providers: eq_providers,
    provider_429_cooldown_seconds:
      parse_int.("EQUITY_PROVIDER_429_COOLDOWN_SECONDS", Keyword.get(eq_defaults, :provider_429_cooldown_seconds, 60)),
    ai_enabled: parse_bool.("EQUITY_AI_ENABLED", Keyword.get(eq_defaults, :ai_enabled, true)),
    ai_provider:
      PersonalFinancial.Equities.Service.parse_ai_provider(
        System.get_env("EQUITY_AI_PROVIDER") || Keyword.get(eq_defaults, :ai_provider, :anthropic)
      ),
    ai_model: System.get_env("EQUITY_AI_MODEL") || Keyword.get(eq_defaults, :ai_model, "claude-sonnet-5-5"),
    gemini_model: System.get_env("EQUITY_GEMINI_MODEL") || Keyword.get(eq_defaults, :gemini_model, "gemini-4-hydrogen"),
    antigravity_agent:
      System.get_env("EQUITY_ANTIGRAVITY_AGENT") ||
        Keyword.get(eq_defaults, :antigravity_agent, "antigravity-preview-09-2026"),
    antigravity_model:
      System.get_env("EQUITY_ANTIGRAVITY_MODEL") || Keyword.get(eq_defaults, :antigravity_model, "gemini-4-hydrogen"),
    ai_quota_hourly: parse_int.("EQUITY_AI_QUOTA_HOURLY", Keyword.get(eq_defaults, :ai_quota_hourly, 15)),
    ai_quota_daily: parse_int.("EQUITY_AI_QUOTA_DAILY", Keyword.get(eq_defaults, :ai_quota_daily, 50)),
    anthropic_api_key: System.get_env("ANTHROPIC_API_KEY"),
    gemini_api_key: System.get_env("GEMINI_API_KEY"),
    twelvedata_api_key: System.get_env("TWELVEDATA_API_KEY"),
    eodhd_api_key: System.get_env("EODHD_API_KEY")
end

if config_env() == :prod do
  database_url =
    System.get_env("DATABASE_URL") ||
      raise """
      environment variable DATABASE_URL is missing.
      For example: postgresql://USER:PASS@HOST:5432/DATABASE?sslmode=require
      """

  # Support both standard postgresql:// URIs and libpq keyword/value strings
  # (e.g. "host=... port=5432 dbname=postgres user=... password='...' sslmode=require").
  parse_libpq = fn raw ->
    Regex.scan(~r/([A-Za-z_][A-Za-z0-9_]*)=(?:'((?:\\.|[^'\\])*)'|(\S+))/, raw)
    |> Map.new(fn
      [_, k, quoted] ->
        unescaped = quoted |> String.replace("\\'", "'") |> String.replace("\\\\", "\\")
        {String.downcase(k), unescaped}

      [_, k, quoted, ""] ->
        unescaped = quoted |> String.replace("\\'", "'") |> String.replace("\\\\", "\\")
        {String.downcase(k), unescaped}

      [_, k, "", unquoted] ->
        {String.downcase(k), unquoted}
    end)
  end

  is_uri? = String.starts_with?(String.trim(database_url), ["postgres://", "postgresql://"])

  maybe_ipv6 = if System.get_env("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: []

  repo_conn_opts =
    if is_uri? do
      ssl_enabled =
        case System.get_env("PGSSLMODE") do
          "disable" -> false
          _ -> not String.contains?(database_url, "sslmode=disable")
        end

      base = [url: String.trim(database_url)]
      if ssl_enabled, do: base ++ [ssl: [verify: :verify_none]], else: base
    else
      kv = parse_libpq.(database_url)
      sslmode = Map.get(kv, "sslmode") || System.get_env("PGSSLMODE") || "require"
      ssl_enabled = sslmode != "disable"

      port =
        case Integer.parse(Map.get(kv, "port", "5432")) do
          {n, ""} -> n
          _ -> 5432
        end

      base = [
        hostname: Map.fetch!(kv, "host"),
        port: port,
        database: Map.get(kv, "dbname") || Map.get(kv, "database") || "postgres",
        username: Map.fetch!(kv, "user"),
        password: Map.get(kv, "password", "")
      ]

      if ssl_enabled, do: base ++ [ssl: [verify: :verify_none]], else: base
    end

  config :personal_financial,
         PersonalFinancial.Repo,
         repo_conn_opts ++
           [
             pool_size: parse_int.("DB_POOL_SIZE", 5),
             socket_options: maybe_ipv6,
             migration_source: "ecto_schema_migrations"
           ]

  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      Generate one with: mix phx.gen.secret
      """

  host = System.get_env("PHX_HOST") || System.get_env("FLY_APP_NAME") && "#{System.get_env("FLY_APP_NAME")}.fly.dev" || "localhost"
  port = parse_int.("PORT", 8080)

  app_base_origin =
    case System.get_env("APP_BASE_URL") do
      url when is_binary(url) and url != "" ->
        uri = URI.parse(String.trim(url))
        if uri.scheme && uri.host, do: "#{uri.scheme}://#{uri.host}", else: nil

      _ ->
        nil
    end

  fly_origin =
    case System.get_env("FLY_APP_NAME") do
      app when is_binary(app) and app != "" -> "https://#{app}.fly.dev"
      _ -> nil
    end

  extra_origins =
    (System.get_env("SECURITY_ALLOWED_ORIGINS") || "")
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))

  check_origins =
    (["https://#{host}", app_base_origin, fly_origin] ++ extra_origins)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()

  config :personal_financial, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :personal_financial, PersonalFinancialWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    check_origin: check_origins,
    http: [
      ip: {0, 0, 0, 0, 0, 0, 0, 0},
      port: port
    ],
    secret_key_base: secret_key_base
end
