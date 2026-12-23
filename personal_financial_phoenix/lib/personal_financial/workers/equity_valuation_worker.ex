defmodule PersonalFinancial.Workers.EquityValuationWorker do
  @moduledoc """
  Scheduled daily Oban worker (`30 22 * * *` UTC, after EU & US market close)
  plus `@reboot` catch-up for scale-to-zero Fly.io machines.

  On `@reboot`, checks whether a completed run already succeeded since the most
  recent `22:30 UTC` schedule window (`last_scheduled_window/1`); if so, skips in
  ~1ms without hitting Yahoo Finance. Otherwise catches up immediately.
  """
  use Oban.Worker, queue: :equities, max_attempts: 3, unique: [period: 3600]

  import Ecto.Query
  require Logger

  alias PersonalFinancial.Equities.DailySync
  alias PersonalFinancial.Repo

  @schedule_hour_utc 22
  @schedule_minute_utc 30
  @worker_name "PersonalFinancial.Workers.EquityValuationWorker"

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"trigger" => "reboot"}}) do
    window = last_scheduled_window(DateTime.utc_now())

    if already_synced_since?(window) do
      Logger.debug("[EquityValuationWorker] reboot catch-up skipped (already synced since #{DateTime.to_iso8601(window)})")
      :ok
    else
      Logger.info("[EquityValuationWorker] reboot catch-up running (missed #{DateTime.to_iso8601(window)} window)")
      run_sync()
    end
  end

  def perform(%Oban.Job{}) do
    run_sync()
  end

  @doc """
  Returns the most recent `22:30:00 UTC` schedule boundary at or before `now`.
  """
  def last_scheduled_window(%DateTime{} = now) do
    today_window = DateTime.new!(DateTime.to_date(now), Time.new!(@schedule_hour_utc, @schedule_minute_utc, 0), "Etc/UTC")

    if DateTime.compare(now, today_window) != :lt do
      today_window
    else
      DateTime.add(today_window, -86_400, :second)
    end
  end

  def already_synced_since?(%DateTime{} = since_utc) do
    since_naive = DateTime.to_naive(since_utc)

    Repo.exists?(
      from j in "oban_jobs",
        where:
          j.worker == ^@worker_name and
            j.state == "completed" and
            not is_nil(j.completed_at) and
            j.completed_at >= ^since_naive
    )
  end

  defp run_sync do
    {:ok, summary} = DailySync.sync_all()

    Logger.info(
      "[EquityValuationWorker] eligible=#{summary.eligible} unique_tickers=#{summary.unique_tickers} " <>
        "updated=#{summary.updated} unchanged=#{summary.unchanged} skipped=#{summary.skipped} failed=#{summary.failed}"
    )

    if summary.eligible > 0 and summary.updated == 0 and summary.unchanged == 0 and summary.failed > 0 do
      {:error, "all #{summary.failed} equity quote fetches failed"}
    else
      :ok
    end
  end
end
