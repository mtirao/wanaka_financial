defmodule EquityDashboardWeb.HealthController do
  use EquityDashboardWeb, :controller

  def index(conn, _params) do
    json(conn, %{status: "ok", app: "wanaka_equity_intelligence"})
  end
end
