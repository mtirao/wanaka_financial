defmodule PersonalFinancial.RateLimiter do
  @moduledoc """
  In-memory ETS-backed sliding-window rate limiter and multi-window quota
  tracker, matching the semantics of Haskell's `RateLimiter.hs`.

  Supports:
  - Atomic single-window and multi-window `check_and_record/4` (used by IP auth
    rate limiting and per-user AI quotas).
  - Separate `check_exceeded/3` + `record_hit/3` + `reset_key/1` (used for
    per-account failed-login rate limiting).
  """
  use GenServer

  @table :wanaka_rate_limiter
  @max_tracked_keys 10_000

  @type rule :: %{max_requests: non_neg_integer(), window_seconds: pos_integer()}
  @type decision :: {:allowed, non_neg_integer()} | {:exceeded, pos_integer()}

  # ------------------------------------------------------------------ Client API

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @spec check_and_record(String.t(), [rule()], pos_integer(), integer()) :: decision()
  def check_and_record(key, rules, cost \\ 1, now_ms \\ System.system_time(:millisecond)) do
    GenServer.call(__MODULE__, {:check_and_record, key, rules, cost, now_ms})
  end

  @spec check_exceeded(String.t(), rule(), integer()) :: decision()
  def check_exceeded(key, rule, now_ms \\ System.system_time(:millisecond)) do
    GenServer.call(__MODULE__, {:check_exceeded, key, rule, now_ms})
  end

  @spec record_hit(String.t(), pos_integer(), integer()) :: :ok
  def record_hit(key, window_seconds, now_ms \\ System.system_time(:millisecond)) do
    GenServer.call(__MODULE__, {:record_hit, key, window_seconds, now_ms})
  end

  @spec reset_key(String.t()) :: :ok
  def reset_key(key) do
    GenServer.call(__MODULE__, {:reset_key, key})
  end

  @spec clear_all() :: :ok
  def clear_all do
    GenServer.call(__MODULE__, :clear_all)
  end

  # ------------------------------------------------------------------ GenServer

  @impl true
  def init(_opts) do
    table = :ets.new(@table, [:named_table, :set, :protected])
    {:ok, %{table: table}}
  end

  @impl true
  def handle_call({:check_exceeded, key, %{max_requests: max_req, window_seconds: win_s}, now_ms}, _from, state) do
    if max_req <= 0 or win_s <= 0 do
      {:reply, {:allowed, 1_000_000}, state}
    else
      win_ms = win_s * 1_000
      active = get_active(state.table, key, now_ms, win_ms)
      put_or_delete(state.table, key, active)

      case active do
        [oldest | _] when length(active) >= max_req ->
          {:reply, {:exceeded, retry_seconds(now_ms, win_ms, oldest)}, state}

        _ ->
          {:reply, {:allowed, max(0, max_req - length(active))}, state}
      end
    end
  end

  def handle_call({:record_hit, key, win_s, now_ms}, _from, state) do
    if win_s > 0 do
      win_ms = win_s * 1_000
      active = get_active(state.table, key, now_ms, win_ms)
      :ets.insert(state.table, {key, active ++ [now_ms]})
      prune_if_oversized(state.table, now_ms, win_ms)
    end

    {:reply, :ok, state}
  end

  def handle_call({:reset_key, key}, _from, state) do
    :ets.delete(state.table, key)
    {:reply, :ok, state}
  end

  def handle_call(:clear_all, _from, state) do
    :ets.delete_all_objects(state.table)
    {:reply, :ok, state}
  end

  def handle_call({:check_and_record, key, rules, cost, now_ms}, _from, state) do
    active_rules = Enum.filter(rules, fn r -> r.max_requests > 0 and r.window_seconds > 0 end)

    if cost <= 0 or active_rules == [] do
      {:reply, {:allowed, 1_000_000}, state}
    else
      max_win_ms = active_rules |> Enum.map(&(&1.window_seconds * 1_000)) |> Enum.max()
      existing = get_active(state.table, key, now_ms, max_win_ms)

      violations =
        for r <- active_rules,
            win_ms = r.window_seconds * 1_000,
            in_win = Enum.filter(existing, &(now_ms - &1 < win_ms)),
            length(in_win) + cost > r.max_requests do
          violation_retry(now_ms, win_ms, r.max_requests, in_win, cost)
        end

      case violations do
        [_ | _] ->
          put_or_delete(state.table, key, existing)
          {:reply, {:exceeded, Enum.max(violations)}, state}

        [] ->
          next_list = existing ++ List.duplicate(now_ms, cost)
          :ets.insert(state.table, {key, next_list})
          prune_if_oversized(state.table, now_ms, max_win_ms)

          min_rem =
            active_rules
            |> Enum.map(fn r ->
              win_ms = r.window_seconds * 1_000
              in_win_count = Enum.count(existing, &(now_ms - &1 < win_ms))
              max(0, r.max_requests - in_win_count - cost)
            end)
            |> Enum.min()

          {:reply, {:allowed, min_rem}, state}
      end
    end
  end

  # ------------------------------------------------------------------ Helpers

  defp get_active(table, key, now_ms, win_ms) do
    case :ets.lookup(table, key) do
      [{^key, timestamps}] -> Enum.filter(timestamps, &(now_ms - &1 < win_ms))
      [] -> []
    end
  end

  defp put_or_delete(table, key, []), do: :ets.delete(table, key)
  defp put_or_delete(table, key, active), do: :ets.insert(table, {key, active})

  defp retry_seconds(now_ms, win_ms, oldest_ms) do
    remaining_ms = oldest_ms + win_ms - now_ms
    max(1, ceil(remaining_ms / 1_000))
  end

  defp violation_retry(now_ms, win_ms, max_req, in_win, cost) do
    if cost > max_req do
      max(1, ceil(win_ms / 1_000))
    else
      needed = length(in_win) + cost - max_req

      case Enum.drop(in_win, needed - 1) do
        [t_exp | _] -> retry_seconds(now_ms, win_ms, t_exp)
        [] -> max(1, ceil(win_ms / 1_000))
      end
    end
  end

  defp prune_if_oversized(table, now_ms, max_win_ms) do
    if :ets.info(table, :size) > @max_tracked_keys do
      table
      |> :ets.tab2list()
      |> Enum.each(fn {k, ts} ->
        active = Enum.filter(ts, &(now_ms - &1 < max_win_ms))
        put_or_delete(table, k, active)
      end)
    end
  end
end
