defmodule PersonalFinancial.Workers.EquityValuationWorker do
  @moduledoc """
  Scheduled daily Oban worker (`30 22 * * *` UTC, after EU & US market close)
  that refreshes market-close valuations for enabled users' equity holdings
  that track share quantities.
  """
  use Oban.Worker, queue: :equities, max_attempts: 3, unique: [period: 3600]

  require Logger

  alias PersonalFinancial.Equities.DailySync

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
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
