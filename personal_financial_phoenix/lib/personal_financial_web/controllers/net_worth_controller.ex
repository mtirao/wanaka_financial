defmodule PersonalFinancialWeb.NetWorthController do
  use PersonalFinancialWeb, :controller

  alias PersonalFinancial.NetWorth

  def show(conn, params) do
    currency =
      case Map.get(params, "currency") do
        c when is_binary(c) and c != "" -> c
        _ -> "USD"
      end

    json(conn, NetWorth.get_summary(conn.assigns.current_user.user_id, currency))
  end
end
