defmodule EquityDashboardWeb.BrowserAuthController do
  use EquityDashboardWeb, :controller

  alias EquityDashboard.Accounts

  def login(conn, params) do
    username = Map.get(params, "username", "")
    password = Map.get(params, "password", "")
    remember = Map.get(params, "remember_me") in ["true", "on", "1", true]

    case Accounts.login(username, password, remember) do
      {:ok, %{token: token, remember: rem?}} ->
        conn
        |> put_resp_cookie(Accounts.cookie_name(), token, Accounts.session_cookie_opts(rem?))
        |> put_session(:wanaka_token, token)
        |> redirect(to: "/")

      {:error, _code, msg} ->
        conn |> put_flash(:error, msg) |> redirect(to: "/login")
    end
  end

  def logout(conn, _params) do
    conn = fetch_cookies(conn)
    Accounts.logout(conn.req_cookies[Accounts.cookie_name()])

    conn
    |> put_resp_cookie(Accounts.cookie_name(), "", Accounts.expired_cookie_opts())
    |> delete_session(:wanaka_token)
    |> redirect(to: "/login")
  end
end
