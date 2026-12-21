defmodule PersonalFinancial.Equities.Service do
  @moduledoc """
  Supervised equity technical analysis service with TTL/stale cache, provider
  429 cooldown tracking, bounded concurrency, and per-user hourly/daily AI
  summary quotas (via `PersonalFinancial.RateLimiter`).
  """
  use GenServer

  alias PersonalFinancial.Equities.{Anthropic, Indicators, MarketData, Signals}
  alias PersonalFinancial.RateLimiter

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def config do
    cfg = Application.get_env(:personal_financial, :equity, [])

    %{
      period: Keyword.get(cfg, :period, "6mo"),
      interval: Keyword.get(cfg, :interval, "1d"),
      cache_ttl_seconds: max(0, Keyword.get(cfg, :cache_ttl_seconds, 1800)),
      stale_cache_ttl_seconds: max(0, Keyword.get(cfg, :stale_cache_ttl_seconds, 86_400)),
      max_concurrency: max(1, Keyword.get(cfg, :max_concurrency, 4)),
      providers: Keyword.get(cfg, :providers, [:yahoo, :twelvedata, :eodhd]),
      provider_429_cooldown_seconds: max(0, Keyword.get(cfg, :provider_429_cooldown_seconds, 60)),
      ai_enabled: Keyword.get(cfg, :ai_enabled, true),
      ai_model: Keyword.get(cfg, :ai_model, "claude-sonnet-5-5"),
      anthropic_api_key: Keyword.get(cfg, :anthropic_api_key),
      twelvedata_api_key: Keyword.get(cfg, :twelvedata_api_key),
      eodhd_api_key: Keyword.get(cfg, :eodhd_api_key),
      ai_quota_hourly: max(0, Keyword.get(cfg, :ai_quota_hourly, 15)),
      ai_quota_daily: max(0, Keyword.get(cfg, :ai_quota_daily, 50)),
      fetch_fn: Keyword.get(cfg, :fetch_fn)
    }
  end

  def clear_cache do
    GenServer.call(__MODULE__, :clear_cache)
  end

  def normalize_ticker(raw) when is_binary(raw) do
    t = raw |> String.trim() |> String.upcase()

    if t != "" and String.length(t) <= 20 and Regex.match?(~r/^[A-Z0-9.\-^=\/]+$/, t) do
      {:ok, t}
    else
      {:error, "Ticker must be 1 to 20 characters (letters, digits, '.', '-', '^', '=', '/')."}
    end
  end

  def normalize_ticker(_),
    do: {:error, "Ticker must be 1 to 20 characters (letters, digits, '.', '-', '^', '=', '/')."}

  def analyze_tickers_for_user(user_id, ai_requested?, tickers) when is_list(tickers) do
    cfg = config()
    now_s = System.system_time(:second)
    ai_active? = ai_requested? and cfg.ai_enabled and is_binary(cfg.anthropic_api_key) and cfg.anthropic_api_key != ""

    # Count uncached AI summaries before charging quota
    uncached_ai_count =
      if ai_active? do
        Enum.count(tickers, fn t ->
          is_nil(get_cached({t, true}, now_s))
        end)
      else
        0
      end

    with :ok <- check_ai_quota(user_id, uncached_ai_count, cfg) do
      results =
        tickers
        |> Task.async_stream(
          fn ticker -> analyze_one(ticker, ai_requested?, cfg, now_s) end,
          max_concurrency: cfg.max_concurrency,
          timeout: 30_000,
          on_timeout: :kill_task
        )
        |> Enum.map(fn
          {:ok, res} -> res
          {:exit, _} -> {:error, :unavailable, nil, "analysis timed out"}
        end)

      successes = for {:ok, dto} <- results, do: dto

      if successes != [] do
        {:ok, successes}
      else
        case Enum.find(results, &match?({:error, :unavailable, _, _}, &1)) do
          {:error, :unavailable, retry, reason} -> {:error, {:market_data_unavailable, retry, reason}}
          nil -> {:ok, []}
        end
      end
    end
  end

  defp analyze_one(ticker, ai_requested?, cfg, now_s) do
    cache_key = {ticker, ai_requested?}

    case get_cached(cache_key, now_s) do
      {:fresh, dto} ->
        {:ok, dto}

      stale_or_nil ->
        case fetch_bars_via_chain(ticker, cfg, now_s) do
          {:ok, bars} ->
            case Indicators.compute(Indicators.default_config(), ticker, bars) do
              nil ->
                {:error, :not_found}

              ind ->
                ev = Signals.compute(Signals.default_config(), ind)
                {summary, note} = maybe_generate_ai(ai_requested?, cfg, ev)
                dto = Signals.to_insight_dto(ev, summary, note)
                put_cached(cache_key, dto, now_s, cfg)
                {:ok, dto}
            end

          {:error, :not_found} ->
            {:error, :not_found}

          {:error, :unavailable, retry, reason} ->
            case stale_or_nil do
              {:stale, dto} -> {:ok, dto}
              nil -> {:error, :unavailable, retry, reason}
            end
        end
    end
  end

  defp fetch_bars_via_chain(ticker, %{fetch_fn: fun} = cfg, _now_s) when is_function(fun, 3) do
    case fun.(ticker, cfg.period, cfg.interval) do
      {:ok, bars} when is_list(bars) and bars != [] -> {:ok, bars}
      {:ok, []} -> {:error, :not_found}
      {:error, :not_found} -> {:error, :not_found}
      {:error, reason} -> {:error, :unavailable, nil, to_string(reason)}
    end
  end

  defp fetch_bars_via_chain(ticker, cfg, now_s) do
    Enum.reduce_while(cfg.providers, {:error, :not_found, nil, nil}, fn provider, acc ->
      if provider_in_cooldown?(provider, now_s) do
        {:cont, {:error, :unavailable, cfg.provider_429_cooldown_seconds, "#{provider} in cooldown"}}
      else
        case MarketData.fetch_bars(provider, ticker, cfg.period, cfg.interval, cfg) do
          {:ok, bars} ->
            {:halt, {:ok, bars}}

          {:error, :skipped, _, _} ->
            {:cont, acc}

          {:error, :not_found, _, _} ->
            {:cont, acc}

          {:error, :rate_limited, retry, reason} ->
            cooldown = retry || cfg.provider_429_cooldown_seconds
            if cooldown > 0, do: set_cooldown(provider, now_s + cooldown)
            {:cont, {:error, :unavailable, cooldown, reason}}

          {:error, :unavailable, retry, reason} ->
            {:cont, {:error, :unavailable, retry, reason}}
        end
      end
    end)
    |> case do
      {:ok, bars} -> {:ok, bars}
      {:error, :not_found, _, _} -> {:error, :not_found}
      {:error, :unavailable, retry, reason} -> {:error, :unavailable, retry, reason}
    end
  end

  defp maybe_generate_ai(false, _cfg, _ev), do: {nil, nil}

  defp maybe_generate_ai(true, cfg, ev) do
    cond do
      not cfg.ai_enabled ->
        {nil, "AI summaries are disabled on the server."}

      not (is_binary(cfg.anthropic_api_key) and cfg.anthropic_api_key != "") ->
        {nil, "AI summary unavailable: ANTHROPIC_API_KEY is not configured."}

      true ->
        case Anthropic.generate_summary(cfg.anthropic_api_key, cfg.ai_model, ev) do
          {:ok, text} -> {text, nil}
          {:error, note} -> {nil, note}
        end
    end
  end

  defp check_ai_quota(_user_id, 0, _cfg), do: :ok

  defp check_ai_quota(user_id, cost, cfg) do
    rules =
      []
      |> maybe_add_rule(cfg.ai_quota_hourly, 3_600)
      |> maybe_add_rule(cfg.ai_quota_daily, 86_400)

    if rules == [] do
      :ok
    else
      case RateLimiter.check_and_record("equity-ai:#{user_id}", rules, cost) do
        {:allowed, _} ->
          :ok

        {:exceeded, retry_after} ->
          {:error, {:quota_exceeded, retry_after, cfg.ai_quota_hourly, cfg.ai_quota_daily}}
      end
    end
  end

  defp maybe_add_rule(acc, limit, win) when limit > 0, do: [%{max_requests: limit, window_seconds: win} | acc]
  defp maybe_add_rule(acc, _, _), do: acc

  # ------------------------------------------------------------------ GenServer Cache

  @impl true
  def init(_opts), do: {:ok, %{cache: %{}, cooldowns: %{}}}

  defp get_cached(key, now_s), do: GenServer.call(__MODULE__, {:get_cached, key, now_s})
  defp put_cached(key, dto, now_s, cfg), do: GenServer.call(__MODULE__, {:put_cached, key, dto, now_s, cfg})
  defp provider_in_cooldown?(p, now_s), do: GenServer.call(__MODULE__, {:in_cooldown, p, now_s})
  defp set_cooldown(p, until_s), do: GenServer.call(__MODULE__, {:set_cooldown, p, until_s})

  @impl true
  def handle_call(:clear_cache, _from, _state), do: {:reply, :ok, %{cache: %{}, cooldowns: %{}}}

  def handle_call({:get_cached, key, now_s}, _from, state) do
    reply =
      case Map.get(state.cache, key) do
        %{dto: dto, fresh_until: f, stale_until: s} ->
          cond do
            now_s < f -> {:fresh, dto}
            now_s < s -> {:stale, dto}
            true -> nil
          end

        nil ->
          nil
      end

    {:reply, reply, state}
  end

  def handle_call({:put_cached, key, dto, now_s, cfg}, _from, state) do
    if cfg.cache_ttl_seconds > 0 or cfg.stale_cache_ttl_seconds > 0 do
      entry = %{
        dto: dto,
        fresh_until: now_s + cfg.cache_ttl_seconds,
        stale_until: now_s + max(cfg.cache_ttl_seconds, cfg.stale_cache_ttl_seconds)
      }

      {:reply, :ok, %{state | cache: Map.put(state.cache, key, entry)}}
    else
      {:reply, :ok, state}
    end
  end

  def handle_call({:in_cooldown, provider, now_s}, _from, state) do
    until_s = Map.get(state.cooldowns, provider, 0)
    {:reply, now_s < until_s, state}
  end

  def handle_call({:set_cooldown, provider, until_s}, _from, state) do
    {:reply, :ok, %{state | cooldowns: Map.put(state.cooldowns, provider, until_s)}}
  end
end
