defmodule PersonalFinancial.Workers.FxSnapshotWorker do
  @moduledoc """
  Scheduled daily Oban worker (`15 0 * * *`) that fetches and persists today's
  USD-anchored FX snapshot in `fx_rate_snapshots` for accurate historical
  net-worth conversion and offline resilience.
  """
  use Oban.Worker, queue: :fx, max_attempts: 4

  require Logger

  alias PersonalFinancial.Fx.Cache

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    case Cache.sync_today_snapshot() do
      {:ok, snap} ->
        Logger.info("[FxSnapshotWorker] persisted snapshot as_of=#{snap.as_of} source=#{snap.source} currencies=#{map_size(snap.per_usd_rates)}")
        :ok

      {:error, reason} ->
        Logger.warning("[FxSnapshotWorker] sync failed: #{reason}")
        {:error, reason}
    end
  end
end
