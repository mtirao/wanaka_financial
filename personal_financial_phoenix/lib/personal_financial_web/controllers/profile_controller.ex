defmodule PersonalFinancialWeb.ProfileController do
  use PersonalFinancialWeb, :controller

  alias PersonalFinancial.Profiles

  def show(conn, _params) do
    case Profiles.get_profile(conn.assigns.current_user.user_id) do
      nil -> {:error, 404, "PROFILE_NOT_FOUND", "No profile exists for this user."}
      profile -> json(conn, Profiles.to_dto(profile))
    end
  end

  def create(conn, params) do
    with :ok <- Profiles.create_profile(conn.assigns.current_user.user_id, params) do
      send_resp(conn, 204, "")
    end
  end

  def update(conn, params) do
    with :ok <- Profiles.update_profile(conn.assigns.current_user.user_id, params) do
      send_resp(conn, 204, "")
    end
  end
end
