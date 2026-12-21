defmodule PersonalFinancialWeb.HealthController do
  use PersonalFinancialWeb, :controller

  def index(conn, _params) do
    json(conn, %{status: "ok"})
  end

  def method_not_allowed(_conn, _params) do
    {:error, 405, "METHOD_NOT_ALLOWED", "Method not allowed."}
  end
end
