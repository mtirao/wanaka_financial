defmodule EquityDashboardWeb.LiveAuth do
  @moduledoc """
  LiveView `on_mount` hooks authenticating users against the shared Wanaka
  `sessions` table and populating common shell assigns.
  """
  import Phoenix.Component
  import Phoenix.LiveView

  alias EquityDashboard.{Accounts, InvestorProfiles, Preferences}
  alias EquityDashboardWeb.Format

  def on_mount(:redirect_if_authenticated, _params, session, socket) do
    case resolve_user(session) do
      nil -> {:cont, assign(socket, :current_user, nil)}
      _user -> {:halt, push_navigate(socket, to: "/")}
    end
  end

  def on_mount(:ensure_authenticated, _params, session, socket) do
    case resolve_user(session) do
      nil -> {:halt, redirect(socket, to: "/login")}
      current_user -> {:cont, mount_shell_assigns(socket, current_user)}
    end
  end

  defp resolve_user(session) do
    case Accounts.authenticate_session_token(session["wanaka_token"]) do
      {:ok, cu} -> cu
      :error -> nil
    end
  end

  defp mount_shell_assigns(socket, current_user) do
    uid = current_user.user_id
    profile = Accounts.get_profile(uid)
    name = Format.display_name(profile, current_user.username)
    prefs = Preferences.get_preferences(uid)
    ai_engine = Preferences.resolved_ai_engine(uid)
    standing = InvestorProfiles.ui_standing(uid)
    pf_url = Application.get_env(:equity_dashboard, :links, []) |> Keyword.get(:personal_financial_url, "http://localhost:4000")

    socket
    |> assign(:current_user, current_user)
    |> assign(:profile, profile)
    |> assign(:display_name, name)
    |> assign(:initials, Format.initials_of(name))
    |> assign(:base_currency, prefs.base_currency)
    |> assign(:ai_engine, ai_engine)
    |> assign(:investor_standing, standing)
    |> assign(:personal_financial_url, pf_url)
  end
end
