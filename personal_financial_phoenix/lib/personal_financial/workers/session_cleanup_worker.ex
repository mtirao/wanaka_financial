defmodule PersonalFinancial.Workers.SessionCleanupWorker do
  @moduledoc """
  Periodic Oban worker that prunes expired rows from `sessions` and `auth_tokens`.
  Scheduled hourly via `Oban.Plugins.Cron`.
  """
  use Oban.Worker, queue: :default, max_attempts: 3

  import Ecto.Query
  require Logger

  alias PersonalFinancial.Accounts.{AuthToken, Session}
  alias PersonalFinancial.Repo

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    now = DateTime.utc_now()
    {sessions_deleted, _} = Repo.delete_all(from s in Session, where: s.expires_at <= ^now)
    {tokens_deleted, _} = Repo.delete_all(from t in AuthToken, where: t.expires_at <= ^now)

    Logger.debug("[SessionCleanupWorker] pruned sessions=#{sessions_deleted} auth_tokens=#{tokens_deleted}")
    :ok
  end
end
