defmodule PersonalFinancialWeb.ConnCase do
  use ExUnit.CaseTemplate

  using do
    quote do
      @endpoint PersonalFinancialWeb.Endpoint

      use PersonalFinancialWeb, :verified_routes

      import Plug.Conn
      import Phoenix.ConnTest
      import PersonalFinancialWeb.ConnCase
      import PersonalFinancial.Fixtures
    end
  end

  setup tags do
    PersonalFinancial.DataCase.setup_sandbox(tags)
    PersonalFinancial.RateLimiter.clear_all()
    {:ok, conn: Phoenix.ConnTest.build_conn()}
  end

  def put_json_headers(conn) do
    conn
    |> Plug.Conn.put_req_header("content-type", "application/json")
    |> Plug.Conn.put_req_header("accept", "application/json")
  end

  def with_session_cookie(conn, token) do
    Plug.Test.put_req_cookie(conn, PersonalFinancial.Accounts.cookie_name(), token)
  end
end
