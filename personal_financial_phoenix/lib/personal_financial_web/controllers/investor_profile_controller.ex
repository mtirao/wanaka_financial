defmodule PersonalFinancialWeb.InvestorProfileController do
  use PersonalFinancialWeb, :controller

  alias PersonalFinancial.InvestorProfiles

  def show(conn, _params) do
    with {:ok, dto} <- InvestorProfiles.get_investor_profile(conn.assigns.current_user.user_id) do
      json(conn, dto)
    end
  end

  def update(conn, params) do
    with {:ok, dto} <- InvestorProfiles.assess(conn.assigns.current_user.user_id, params) do
      json(conn, dto)
    end
  end
end
