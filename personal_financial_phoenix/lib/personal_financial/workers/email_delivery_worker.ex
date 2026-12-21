defmodule PersonalFinancial.Workers.EmailDeliveryWorker do
  @moduledoc """
  Async retryable Oban worker for transactional emails (verification, password
  reset, password changed, beta invites).
  """
  use Oban.Worker, queue: :mailers, max_attempts: 5

  alias PersonalFinancial.Email

  @spec enqueue(String.t(), map()) :: {:ok, Oban.Job.t()} | {:error, Ecto.Changeset.t()}
  def enqueue(kind, args) when is_binary(kind) and is_map(args) do
    args
    |> Map.put("kind", kind)
    |> __MODULE__.new()
    |> Oban.insert()
  end

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"kind" => "verification", "to" => to, "token" => token}}) do
    Email.deliver(Email.verification_email(to, token))
  end

  def perform(%Oban.Job{args: %{"kind" => "password_reset", "to" => to, "token" => token}}) do
    Email.deliver(Email.password_reset_email(to, token))
  end

  def perform(%Oban.Job{args: %{"kind" => "password_changed", "to" => to}}) do
    Email.deliver(Email.password_changed_email(to))
  end

  def perform(%Oban.Job{args: %{"kind" => "invite", "to" => to, "code" => code} = args}) do
    Email.deliver(Email.invite_email(to, code, Map.get(args, "expires_days")))
  end
end
