defmodule PersonalFinancial.Release do
  @moduledoc """
  Production release tasks executed via `bin/personal_financial eval` on Fly.io
  (e.g., `release_command = "/app/bin/migrate"` or `scripts/deploy-phoenix-fly.sh cli ...`).
  """

  @app :personal_financial

  alias PersonalFinancial.{Accounts, Email}
  alias PersonalFinancial.Equities.DailySync, as: EquityDailySync
  alias PersonalFinancial.Fx.Cache, as: FxCache

  def migrate do
    load_app()

    for repo <- repos() do
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end

    IO.puts("Ecto migrations applied successfully.")
  end

  def rollback(repo, version) do
    load_app()
    {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :down, to: version))
  end

  def user_add(username, password) do
    with_repos(fn ->
      case Accounts.create_user(username, password) do
        {:ok, user} ->
          IO.puts("Created user #{user.username} with id #{user.id}")

        {:error, reason} ->
          IO.puts(:stderr, reason)
          System.halt(1)
      end
    end)
  end

  def user_password(username, password) do
    with_repos(fn ->
      case Accounts.change_user_password(username, password) do
        :ok ->
          IO.puts("Password changed for #{username}")

        {:error, reason} ->
          IO.puts(:stderr, reason)
          System.halt(1)
      end
    end)
  end

  def invite_create(opts \\ []) do
    with_repos(fn ->
      {:ok, invite} = Accounts.create_invite(opts)
      IO.puts(invite.code)
    end)
  end

  def invite_send(email, opts \\ []) do
    with_repos(fn ->
      note = Keyword.get(opts, :note) || "Invited #{email}"
      {:ok, invite} = Accounts.create_invite(Keyword.put(opts, :note, note))

      case Email.deliver(Email.invite_email(email, invite.code, Keyword.get(opts, :days))) do
        :ok ->
          IO.puts("Created invite #{invite.code} and sent invitation email to #{email}")

        {:error, reason} ->
          IO.puts(:stderr, "Created invite #{invite.code}, but failed to send email: #{inspect(reason)}")
          System.halt(1)
      end
    end)
  end

  def invite_list do
    with_repos(fn ->
      now = DateTime.utc_now()

      case Accounts.list_invites() do
        [] ->
          IO.puts("No invite codes.")

        rows ->
          Enum.each(rows, fn r ->
            status =
              cond do
                not is_nil(r.revoked_at) -> "revoked"
                not is_nil(r.expires_at) and DateTime.compare(r.expires_at, now) != :gt -> "expired"
                r.uses_count >= r.max_uses -> "exhausted"
                true -> "active"
              end

            note_part = if r.note, do: "  note=#{r.note}", else: ""
            IO.puts("#{r.code}  [#{status}]  uses=#{r.uses_count}/#{r.max_uses}#{note_part}")
          end)
      end
    end)
  end

  def invite_revoke(code) do
    with_repos(fn ->
      case Accounts.revoke_invite(code) do
        :ok ->
          IO.puts("Revoked invite code #{code}")

        {:error, reason} ->
          IO.puts(:stderr, reason)
          System.halt(1)
      end
    end)
  end

  def fx_snapshot do
    with_repos(fn ->
      case FxCache.sync_today_snapshot() do
        {:ok, snap} ->
          IO.puts("Persisted FX snapshot for #{snap.as_of} from #{snap.source} (#{map_size(snap.per_usd_rates)} currencies)")

        {:error, reason} ->
          IO.puts(:stderr, "Could not sync FX snapshot: #{reason}")
          System.halt(1)
      end
    end)
  end

  def fx_backfill(from_iso, to_iso) when is_binary(from_iso) and is_binary(to_iso) do
    with_repos(fn ->
      with {:ok, from_day} <- Date.from_iso8601(from_iso),
           {:ok, to_day} <- Date.from_iso8601(to_iso) do
        {fetched, skipped, failed} = FxCache.backfill_date_range(from_day, to_day)
        IO.puts("FX backfill #{from_day} .. #{to_day}: fetched=#{fetched}, skipped=#{skipped}, failed=#{failed}")
      else
        _ ->
          IO.puts(:stderr, "Invalid date range (expected YYYY-MM-DD): #{from_iso} .. #{to_iso}")
          System.halt(1)
      end
    end)
  end

  def sync_equity_valuations do
    with_repos(fn ->
      if is_nil(Process.whereis(FxCache)), do: {:ok, _} = FxCache.start_link()
      {:ok, summary} = EquityDailySync.sync_all()

      IO.puts(
        "Equity daily sync complete: eligible=#{summary.eligible} unique_tickers=#{summary.unique_tickers} " <>
          "updated=#{summary.updated} unchanged=#{summary.unchanged} skipped=#{summary.skipped} failed=#{summary.failed}"
      )
    end)
  end

  def openapi_json do
    load_app()
    spec = PersonalFinancialWeb.ApiSpec.spec()
    IO.puts(Jason.encode!(spec, pretty: true))
  end

  defp with_repos(fun) do
    load_app()
    {:ok, _} = Application.ensure_all_started(:req)
    {:ok, _, _} = Ecto.Migrator.with_repo(PersonalFinancial.Repo, fn _repo -> fun.() end)
  end

  defp repos do
    Application.fetch_env!(@app, :ecto_repos)
  end

  defp load_app do
    Application.load(@app)
  end
end
