defmodule PersonalFinancial.Workers.FxSnapshotWorker do
  @moduledoc """
  Scheduled daily Oban worker (`15 0 * * *` UTC) plus `@reboot` catch-up for
  scale-to-zero Fly.io machines. Fetches and persists today's USD-anchored FX
  snapshot in `fx_rate_snapshots` for accurate historical net-worth conversion.
  """
  use Oban.Worker, queue: :fx, max_attempts: 4, unique: [period: 3600]

  import Ecto.Query
  require Logger

  alias PersonalFinancial.Fx.{Cache, FxRateSnapshot}
  alias PersonalFinancial.Repo

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"trigger" => "reboot"}}) do
    today = Date.utc_today()

    if Repo.exists?(from s in FxRateSnapshot, where: s.as_of == ^today) do
      Logger.debug("[FxSnapshotWorker] reboot catch-up skipped (snapshot for #{today} already persisted)")
      :ok
    else
      Logger.info("[FxSnapshotWorker] reboot catch-up running for #{today}")
      run_sync()
    end
  end

  def perform(%Oban.Job{}) do
    run_sync()
  end

  defp run_sync do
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
