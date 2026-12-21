defmodule PersonalFinancialWeb.LiveAuth do
  @moduledoc """
  LiveView `on_mount` hooks for authenticating users via the shared
  `wanaka_session` token and loading shared shell state (display name,
  initials, base currency, and investor-profile standing).
  """
  import Phoenix.Component
  import Phoenix.LiveView

  alias PersonalFinancial.{Accounts, InvestorProfiles, Preferences, Profiles}
  alias PersonalFinancialWeb.Format

  @review_reminder_days 30

  def on_mount(:mount_current_user, _params, session, socket) do
    user = resolve_user(session)
    {:cont, assign(socket, :current_user, user)}
  end

  def on_mount(:redirect_if_authenticated, _params, session, socket) do
    case resolve_user(session) do
      nil ->
        {:cont, assign(socket, :current_user, nil)}

      _user ->
        {:halt, push_navigate(socket, to: "/overview")}
    end
  end

  def on_mount(:ensure_authenticated, _params, session, socket) do
    case resolve_user(session) do
      nil ->
        {:halt, redirect(socket, to: "/login")}

      current_user ->
        {:cont, mount_shell_assigns(socket, current_user)}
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
    profile = Profiles.get_profile(uid)
    name = Format.display_name(profile, current_user.username)
    base_currency = Preferences.get_preferences(uid).baseCurrency
    standing = compute_ui_standing(uid)

    socket
    |> assign(:current_user, current_user)
    |> assign(:profile, profile)
    |> assign(:display_name, name)
    |> assign(:initials, Format.initials_of(name))
    |> assign(:base_currency, base_currency)
    |> assign(:investor_standing, standing)
    |> assign(:gate_modal, false)
  end

  def compute_ui_standing(user_id) do
    now = DateTime.utc_now()

    case InvestorProfiles.check_standing(user_id, now) do
      :missing ->
        %{status: :missing, due_at: nil}

      {:expired, due_at} ->
        %{status: :expired, due_at: due_at}

      {:current, due_at} ->
        days_left = DateTime.diff(due_at, now, :day)

        if days_left <= @review_reminder_days do
          %{status: :due_soon, due_at: due_at, days_left: max(0, days_left)}
        else
          %{status: :current, due_at: due_at}
        end
    end
  end
end
