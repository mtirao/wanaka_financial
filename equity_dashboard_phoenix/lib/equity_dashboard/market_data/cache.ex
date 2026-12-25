defmodule EquityDashboard.MarketData.Cache do
  @moduledoc """
  ETS-backed TTL cache for market data, company fundamentals, SEC EDGAR filings,
  and news feeds. Avoids redundant upstream API calls and rate-limit pressure.
  """

  use GenServer

  @table :equity_market_data_cache
  @cleanup_interval_ms 5 * 60_000

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc """
  Fetches `key` from cache if fresh; otherwise calls `fun.()` and caches `{:ok, value}`
  for `ttl_ms` milliseconds. Pass `bypass_cache: true` in `opts` to force a refresh.
  """
  def fetch(key, ttl_ms, fun, opts \\ []) when is_integer(ttl_ms) and ttl_ms > 0 and is_function(fun, 0) do
    if Keyword.get(opts, :bypass_cache, false) do
      compute_and_store(key, ttl_ms, fun)
    else
      case get(key) do
        {:ok, val} -> {:ok, val}
        :miss -> compute_and_store(key, ttl_ms, fun)
      end
    end
  end

  def get(key) do
    if table_exists?() do
      now = System.monotonic_time(:millisecond)

      case :ets.lookup(@table, key) do
        [{^key, val, expires_at}] when expires_at > now ->
          {:ok, val}

        [{^key, _val, _expired}] ->
          :ets.delete(@table, key)
          :miss

        [] ->
          :miss
      end
    else
      :miss
    end
  end

  def put(key, val, ttl_ms) when is_integer(ttl_ms) and ttl_ms > 0 do
    if table_exists?() do
      expires_at = System.monotonic_time(:millisecond) + ttl_ms
      :ets.insert(@table, {key, val, expires_at})
    end

    :ok
  end

  def delete(key) do
    if table_exists?(), do: :ets.delete(@table, key)
    :ok
  end

  def clear do
    if table_exists?(), do: :ets.delete_all_objects(@table)
    :ok
  end

  defp compute_and_store(key, ttl_ms, fun) do
    case fun.() do
      {:ok, val} ->
        put(key, val, ttl_ms)
        {:ok, val}

      other ->
        other
    end
  end

  defp table_exists?, do: :ets.whereis(@table) != :undefined

  # ------------------------------------------------------------------ GenServer

  @impl true
  def init(_opts) do
    :ets.new(@table, [:named_table, :public, :set, read_concurrency: true, write_concurrency: true])
    schedule_cleanup()
    {:ok, %{}}
  end

  @impl true
  def handle_info(:cleanup, state) do
    now = System.monotonic_time(:millisecond)

    if table_exists?() do
      :ets.select_delete(@table, [{{:_, :_, :"$1"}, [{:<, :"$1", now}], [true]}])
    end

    schedule_cleanup()
    {:noreply, state}
  end

  defp schedule_cleanup do
    Process.send_after(self(), :cleanup, @cleanup_interval_ms)
  end
end
