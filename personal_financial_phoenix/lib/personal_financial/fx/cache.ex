defmodule PersonalFinancial.Fx.Cache do
  @moduledoc """
  Dynamic FX service supervised as a GenServer:
  - single-flight in-memory TTL caching of the current USD-anchored snapshot,
  - cold-start warm-up and write-through persistence in `fx_rate_snapshots`,
  - stale / DB / offline fallback resilience,
  - bounded concurrent historical backfill for Net Worth charts,
  - CLI/Oban helpers `sync_today_snapshot/0` and `backfill_date_range/2`.
  """
  use GenServer

  import Ecto.Query
  require Logger

  alias PersonalFinancial.Fx.{Client, FxRateSnapshot, Math}
  alias PersonalFinancial.Repo

  # ------------------------------------------------------------------ Public API

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def fx_config do
    cfg = Application.get_env(:personal_financial, :fx, [])

    %{
      provider: Keyword.get(cfg, :provider, :auto),
      cache_ttl_seconds: max(0, Keyword.get(cfg, :cache_ttl_seconds, 3600)),
      retry_backoff_seconds: max(0, Keyword.get(cfg, :retry_backoff_seconds, 60)),
      timeout_seconds: max(1, Keyword.get(cfg, :timeout_seconds, 8)),
      historical_backfill: Keyword.get(cfg, :historical_backfill, true),
      max_backfill_per_request: max(0, Keyword.get(cfg, :max_backfill_per_request, 10))
    }
  end

  def clear_cache do
    GenServer.call(__MODULE__, :clear_cache)
  end

  def get_fx_rates(base \\ "USD") do
    cfg = fx_config()

    case cfg.provider do
      :static ->
        Math.rates_for(base, Date.utc_today())

      _ ->
        snap = get_current_snapshot(cfg)
        Math.rebase_snapshot(base, snap)
    end
  end

  def get_fx_history(base, raw_dates) when is_list(raw_dates) do
    cfg = fx_config()

    case cfg.provider do
      :static ->
        Math.constant_history(Math.rates_for(base, Date.utc_today()))

      _ ->
        now = DateTime.utc_now()
        today = DateTime.to_date(now)
        current_snap = get_current_snapshot(cfg)
        max_day = Enum.reduce(raw_dates, max_date(today, current_snap.as_of), &max_date/2)
        db_snaps = load_history_from_db(max_day)
        existing_days = MapSet.new([current_snap.as_of | Enum.map(db_snaps, & &1.as_of)])
        backfilled = backfill_missing_dates(cfg, now, today, existing_days, raw_dates)
        Math.build_fx_history(base, current_snap, db_snaps ++ backfilled)
    end
  end

  def sync_today_snapshot do
    cfg = fx_config()
    now = DateTime.utc_now()

    case cfg.provider do
      :static ->
        snap = %{as_of: DateTime.to_date(now), source: Math.sample_source(), per_usd_rates: Math.fallback_per_usd()}
        upsert_snapshot(snap, now)
        {:ok, snap}

      provider ->
        case Client.fetch_fx_snapshot(cfg.timeout_seconds, provider, DateTime.to_date(now)) do
          {:ok, snap} ->
            case upsert_snapshot(snap, now) do
              :ok ->
                if cfg.cache_ttl_seconds > 0 do
                  GenServer.call(__MODULE__, {:put_cached, snap, true, DateTime.add(now, cfg.cache_ttl_seconds, :second)})
                end

                {:ok, snap}

              {:error, err} ->
                {:error, "fetched FX snapshot but DB save failed: #{inspect(err)}"}
            end

          {:error, err} ->
            {:error, err}
        end
    end
  end

  def backfill_date_range(%Date{} = from_day, %Date{} = to_day) do
    cfg = fx_config()

    cond do
      Date.compare(from_day, to_day) == :gt ->
        {0, 0, 0}

      cfg.provider == :static ->
        Logger.warning("[fx] fx.provider is static; skipping historical backfill")
        {0, 0, Date.diff(to_day, from_day) + 1}

      true ->
        all_days = Date.range(from_day, to_day) |> Enum.to_list()

        existing =
          from(s in FxRateSnapshot, where: s.as_of >= ^from_day and s.as_of <= ^to_day, select: s.as_of)
          |> Repo.all()
          |> MapSet.new()

        to_fetch = Enum.reject(all_days, &MapSet.member?(existing, &1))
        skipped = length(all_days) - length(to_fetch)
        now = DateTime.utc_now()

        results =
          to_fetch
          |> Task.async_stream(
            fn day ->
              case Client.fetch_historical_fx_snapshot(cfg.timeout_seconds, cfg.provider, day) do
                {:ok, snap} ->
                  case upsert_snapshot(snap, now) do
                    :ok -> {:ok, snap}
                    {:error, err} -> {:error, {day, "DB save failed: #{inspect(err)}"}}
                  end

                {:error, err} ->
                  {:error, {day, err}}
              end
            end,
            max_concurrency: 4,
            timeout: (cfg.timeout_seconds + 5) * 1_000,
            on_timeout: :kill_task
          )
          |> Enum.map(fn
            {:ok, res} -> res
            {:exit, _} -> {:error, {from_day, "timeout"}}
          end)

        fetched = Enum.count(results, &match?({:ok, _}, &1))
        failed = length(results) - fetched
        {fetched, skipped, failed}
    end
  end

  # ------------------------------------------------------------------ DB Persistence

  def upsert_snapshot(%{as_of: as_of, source: source, per_usd_rates: rates}, %DateTime{} = now) do
    %FxRateSnapshot{
      as_of: as_of,
      source: source,
      rates: rates,
      fetched_at: now
    }
    |> Repo.insert(
      on_conflict: [set: [source: source, rates: rates, fetched_at: now]],
      conflict_target: [:as_of]
    )
    |> case do
      {:ok, _} -> :ok
      {:error, err} -> {:error, err}
    end
  rescue
    e -> {:error, e}
  end

  def load_latest_from_db do
    case Repo.one(from s in FxRateSnapshot, order_by: [desc: s.as_of], limit: 1) do
      nil ->
        nil

      %FxRateSnapshot{} = row ->
        {row_to_snapshot(row), row.fetched_at}
    end
  rescue
    e ->
      Logger.warning("[fx] could not load latest FX snapshot from DB: #{inspect(e)}")
      nil
  end

  def load_history_from_db(%Date{} = max_day) do
    from(s in FxRateSnapshot, where: s.as_of <= ^max_day, order_by: [asc: s.as_of])
    |> Repo.all()
    |> Enum.map(&row_to_snapshot/1)
  rescue
    e ->
      Logger.warning("[fx] could not load historical FX snapshots from DB: #{inspect(e)}")
      []
  end

  defp row_to_snapshot(%FxRateSnapshot{} = row) do
    %{
      as_of: row.as_of,
      source: row.source,
      per_usd_rates: Math.sanitize_per_usd_rates(row.rates || %{})
    }
  end

  # ------------------------------------------------------------------ GenServer

  @impl true
  def init(_opts) do
    {:ok, %{cached: nil, missing_dates: MapSet.new()}}
  end

  @impl true
  def handle_call(:clear_cache, _from, _state) do
    {:reply, :ok, %{cached: nil, missing_dates: MapSet.new()}}
  end

  def handle_call({:put_cached, snap, live?, expires_at}, _from, state) do
    {:reply, :ok, %{state | cached: %{snapshot: snap, live?: live?, expires_at: expires_at}}}
  end

  def handle_call({:get_current, cfg}, _from, state) do
    now = DateTime.utc_now()

    case state.cached do
      %{snapshot: snap, expires_at: exp} when not is_nil(exp) ->
        if DateTime.compare(now, exp) == :lt do
          {:reply, snap, state}
        else
          {snap2, next_cached} = refresh_snapshot(cfg, now, state.cached)
          {:reply, snap2, %{state | cached: next_cached}}
        end

      prev ->
        {snap2, next_cached} = refresh_snapshot(cfg, now, prev)
        {:reply, snap2, %{state | cached: next_cached}}
    end
  end

  def handle_call(:get_missing_dates, _from, state) do
    {:reply, state.missing_dates, state}
  end

  def handle_call({:mark_missing, day}, _from, state) do
    {:reply, :ok, %{state | missing_dates: MapSet.put(state.missing_dates, day)}}
  end

  # ------------------------------------------------------------------ Internal helpers

  defp get_current_snapshot(cfg) do
    GenServer.call(__MODULE__, {:get_current, cfg}, max(15_000, (cfg.timeout_seconds * 4 + 5) * 1_000))
  end

  defp refresh_snapshot(cfg, now, prev) do
    ttl = cfg.cache_ttl_seconds
    backoff = cfg.retry_backoff_seconds

    warm_db =
      if is_nil(prev) and ttl > 0 do
        case load_latest_from_db() do
          {db_snap, fetched_at} ->
            if DateTime.diff(now, fetched_at, :second) < ttl do
              {db_snap, %{snapshot: db_snap, live?: true, expires_at: DateTime.add(fetched_at, ttl, :second)}}
            else
              nil
            end

          nil ->
            nil
        end
      else
        nil
      end

    case warm_db do
      {snap, cached_entry} ->
        {snap, cached_entry}

      nil ->
        case Client.fetch_fx_snapshot(cfg.timeout_seconds, cfg.provider, DateTime.to_date(now)) do
          {:ok, fresh} ->
            case upsert_snapshot(fresh, now) do
              :ok -> :ok
              {:error, err} -> Logger.warning("[fx] failed to persist daily FX snapshot: #{inspect(err)}")
            end

            entry =
              if ttl > 0 do
                %{snapshot: fresh, live?: true, expires_at: DateTime.add(now, ttl, :second)}
              else
                nil
              end

            {fresh, entry}

          {:error, err} ->
            fallback_on_error(now, backoff, err, prev)
        end
    end
  end

  defp fallback_on_error(now, backoff, err, prev) do
    case prev do
      %{live?: true, snapshot: prev_snap} ->
        stale = mark_cached(prev_snap)
        Logger.warning("[fx] refresh failed (#{err}); serving stale cached rates from #{prev_snap.source}")
        entry = if backoff > 0, do: %{snapshot: stale, live?: true, expires_at: DateTime.add(now, backoff, :second)}, else: nil
        {stale, entry}

      _ ->
        case load_latest_from_db() do
          {db_snap, _fetched_at} ->
            cached_db = mark_cached(db_snap)
            Logger.warning("[fx] live fetch failed (#{err}); serving persisted DB snapshot from #{db_snap.as_of}")
            entry = if backoff > 0, do: %{snapshot: cached_db, live?: true, expires_at: DateTime.add(now, backoff, :second)}, else: nil
            {cached_db, entry}

          nil ->
            fallback = %{
              as_of: DateTime.to_date(now),
              source: Math.fallback_source(),
              per_usd_rates: Math.fallback_per_usd()
            }

            Logger.warning("[fx] live fetch failed (#{err}); serving offline fallback sample rates")
            entry = if backoff > 0, do: %{snapshot: fallback, live?: false, expires_at: DateTime.add(now, backoff, :second)}, else: nil
            {fallback, entry}
        end
    end
  end

  defp backfill_missing_dates(cfg, now, today, existing_days, raw_dates) do
    if not cfg.historical_backfill or cfg.max_backfill_per_request <= 0 do
      []
    else
      known_missing = GenServer.call(__MODULE__, :get_missing_dates)

      candidates =
        raw_dates
        |> Enum.uniq()
        |> Enum.filter(fn d ->
          Date.compare(d, today) == :lt and
            not MapSet.member?(existing_days, d) and
            not MapSet.member?(known_missing, d)
        end)
        |> Enum.take(cfg.max_backfill_per_request)

      if candidates == [] do
        []
      else
        candidates
        |> Task.async_stream(
          fn target_day ->
            case Client.fetch_historical_fx_snapshot(cfg.timeout_seconds, cfg.provider, target_day) do
              {:ok, snap} ->
                if snap.as_of != target_day do
                  GenServer.call(__MODULE__, {:mark_missing, target_day})
                end

                _ = upsert_snapshot(snap, now)
                snap

              {:error, _} ->
                GenServer.call(__MODULE__, {:mark_missing, target_day})
                nil
            end
          end,
          max_concurrency: 4,
          timeout: (cfg.timeout_seconds + 5) * 1_000,
          on_timeout: :kill_task
        )
        |> Enum.flat_map(fn
          {:ok, nil} -> []
          {:ok, snap} -> [snap]
          {:exit, _} -> []
        end)
      end
    end
  end

  defp mark_cached(%{source: src} = snap) do
    if String.ends_with?(src, " (cached)"), do: snap, else: %{snap | source: src <> " (cached)"}
  end

  defp max_date(d1, d2) do
    if Date.compare(d1, d2) == :gt, do: d1, else: d2
  end
end
