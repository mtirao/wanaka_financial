defmodule PersonalFinancialWeb.AccountController do
  use PersonalFinancialWeb, :controller

  alias PersonalFinancial.{Accounts, Expenses, Holdings, InvestorProfiles, Nudges, Preferences, Profiles, Shopping}

  @export_schema_version 1

  def export(conn, _params) do
    owner = conn.assigns.current_user.user_id

    case Accounts.get_user(owner) do
      nil ->
        {:error, :unauthorized}

      user ->
        now = DateTime.utc_now()
        profile_dto = case Profiles.get_profile(owner) do
          nil -> nil
          p -> Profiles.to_dto(p)
        end

        preferences_dto = Preferences.get_preferences(owner)

        investor_profile_dto =
          case InvestorProfiles.get_investor_profile(owner, now) do
            {:ok, dto} -> dto
            _ -> nil
          end

        filename = "wanaka-account-export-#{Calendar.strftime(now, "%Y-%m-%d")}.json"

        payload = %{
          schemaVersion: @export_schema_version,
          exportedAt: DateTime.to_iso8601(now),
          account: %{
            id: user.id,
            username: user.username,
            status: user.status,
            emailVerified: not is_nil(user.email_verified_at),
            emailVerifiedAt: user.email_verified_at && DateTime.to_iso8601(user.email_verified_at),
            createdAt: DateTime.to_iso8601(user.created_at)
          },
          profile: profile_dto,
          preferences: preferences_dto,
          investorProfile: investor_profile_dto,
          assets: Holdings.list_assets(owner),
          valuations: Holdings.list_all_valuations(owner),
          expenses: Expenses.list_expenses(owner),
          shopping: Shopping.export_data(owner),
          nudges: Nudges.export_data(owner)
        }

        conn
        |> put_resp_header("content-disposition", "attachment; filename=\"#{filename}\"")
        |> put_resp_header("cache-control", "no-store")
        |> json(payload)
    end
  end

  def delete_confirmation(conn, %{"password" => password}) when is_binary(password) do
    with {:ok, result} <- Accounts.request_delete_confirmation(conn.assigns.current_user.user_id, password) do
      json(conn, result)
    end
  end

  def delete_confirmation(_conn, _params) do
    {:error, :bad_request, "key \"password\" must be a string"}
  end

  def delete(conn, _params) do
    confirm_token =
      case get_req_header(conn, "x-delete-confirmation") do
        [tok | _] -> tok
        [] -> nil
      end

    with :ok <- Accounts.delete_account(conn.assigns.current_user.user_id, confirm_token) do
      conn
      |> put_resp_cookie(Accounts.cookie_name(), "", Accounts.expired_cookie_opts())
      |> json(%{ok: true})
    end
  end
end
