defmodule PersonalFinancialWeb.PreferenceController do
  use PersonalFinancialWeb, :controller

  alias PersonalFinancial.Preferences

  def show(conn, _params) do
    json(conn, Preferences.get_preferences(conn.assigns.current_user.user_id))
  end

  def update(conn, params) do
    with {:ok, prefs} <- Preferences.put_preferences(conn.assigns.current_user.user_id, params) do
      json(conn, prefs)
    end
  end

  def patch(conn, params) do
    with {:ok, prefs} <- Preferences.patch_preferences(conn.assigns.current_user.user_id, params) do
      json(conn, prefs)
    end
  end
end
