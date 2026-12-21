defmodule PersonalFinancialWeb.Plugs.SessionAuth do
  @moduledoc """
  Authenticates requests using the `wanaka_session` HttpOnly cookie backed by
  SHA-256 hashed tokens in PostgreSQL `sessions`, matching `Session.hs`.
  """
  import Plug.Conn

  alias PersonalFinancial.Accounts

  def init(opts), do: opts

  def call(conn, _opts) do
    conn = fetch_cookies(conn)
    token = conn.req_cookies[Accounts.cookie_name()]

    case Accounts.authenticate_session_token(token) do
      {:ok, current_user} ->
        assign(conn, :current_user, current_user)

      :error ->
        conn
        |> put_resp_content_type("application/json")
        |> send_resp(
          401,
          Jason.encode!(%{
            errorCode: "UNAUTHORIZED",
            errorMessage: "Sign in to continue.",
            errorDetails: nil
          })
        )
        |> halt()
    end
  end
end
