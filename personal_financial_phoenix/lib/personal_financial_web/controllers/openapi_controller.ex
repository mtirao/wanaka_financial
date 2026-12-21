defmodule PersonalFinancialWeb.OpenApiController do
  use PersonalFinancialWeb, :controller

  alias PersonalFinancialWeb.ApiSpec

  def show(conn, _params) do
    spec = ApiSpec.spec()
    json(conn, OpenApiSpex.OpenApi.to_map(spec))
  end
end
