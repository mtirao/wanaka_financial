defmodule PersonalFinancialWeb.Plugs.BrowserSession do
  @moduledoc """
  Bridges the HttpOnly `wanaka_session` cookie into Phoenix browser requests
  and LiveView WebSocket sessions so `/api/*` and LiveView share a single
  server-side session table.
  """
  import Plug.Conn

  alias PersonalFinancial.Accounts

  def init(opts), do: opts

  def call(conn, _opts) do
    conn = fetch_cookies(conn)
    token = conn.req_cookies[Accounts.cookie_name()]

    case Accounts.authenticate_session_token(token) do
      {:ok, current_user} ->
        conn
        |> assign(:current_user, current_user)
        |> put_session(:wanaka_token, token)

      :error ->
        conn
        |> assign(:current_user, nil)
        |> delete_session(:wanaka_token)
    end
  end
end
