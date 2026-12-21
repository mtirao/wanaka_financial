defmodule PersonalFinancialWeb.Plugs.InvestorProfileGate do
  @moduledoc """
  Enforces the yearly investor-profile review policy before recording/editing
  financial data (assets, debts, valuations, expenses, shopping), matching
  `requireCurrentInvestorProfile` in `InvestorProfileController.hs`.
  """
  import Plug.Conn

  alias PersonalFinancial.InvestorProfiles

  def init(opts), do: opts

  def call(conn, _opts) do
    owner = conn.assigns.current_user.user_id

    case InvestorProfiles.check_standing(owner) do
      {:current, _due_at} ->
        conn

      :missing ->
        conn
        |> put_resp_content_type("application/json")
        |> send_resp(
          403,
          Jason.encode!(%{
            errorCode: "INVESTOR_PROFILE_REQUIRED",
            errorMessage: "Complete your investor profile before adding information.",
            errorDetails: nil
          })
        )
        |> halt()

      {:expired, due_at} ->
        conn
        |> put_resp_content_type("application/json")
        |> send_resp(
          403,
          Jason.encode!(%{
            errorCode: "INVESTOR_PROFILE_EXPIRED",
            errorMessage: "Your investor profile is more than a year old: review it before adding information.",
            errorDetails: %{reviewDueAt: DateTime.to_iso8601(due_at)}
          })
        )
        |> halt()
    end
  end
end
