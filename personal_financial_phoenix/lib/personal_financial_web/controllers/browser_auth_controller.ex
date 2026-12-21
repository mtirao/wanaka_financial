defmodule PersonalFinancialWeb.BrowserAuthController do
  @moduledoc """
  Browser form handlers for sign-in, registration, and sign-out so the
  HttpOnly `wanaka_session` cookie is set/cleared identically for both
  LiveView and `/api/*`.
  """
  use PersonalFinancialWeb, :controller

  alias PersonalFinancial.Accounts

  def login(conn, params) do
    username = Map.get(params, "username", "")
    password = Map.get(params, "password", "")
    remember = Map.get(params, "remember_me") in ["true", "on", "1", true]

    case Accounts.login(username, password, remember) do
      {:ok, %{token: token, remember: rem?}} ->
        conn
        |> put_resp_cookie(Accounts.cookie_name(), token, Accounts.session_cookie_opts(rem?))
        |> put_session(:wanaka_token, token)
        |> redirect(to: "/overview")

      {:error, :rate_limited, msg, _retry} ->
        conn |> put_flash(:error, msg) |> redirect(to: "/login")

      {:error, _status, "ACCOUNT_DISABLED", msg} ->
        conn |> put_flash(:error, msg) |> redirect(to: "/login")

      {:error, _status, "EMAIL_NOT_VERIFIED", msg} ->
        conn |> put_flash(:error, msg) |> redirect(to: "/login")

      {:error, _, _, _} ->
        conn |> put_flash(:error, "Incorrect username or password.") |> redirect(to: "/login")
    end
  end

  def register(conn, params) do
    req = %{
      email: Map.get(params, "email", ""),
      password: Map.get(params, "password", ""),
      invite_code: Map.get(params, "invite_code"),
      remember_me: Map.get(params, "remember_me") in ["true", "on", "1", true]
    }

    case Accounts.register(req) do
      {:ok, %{signed_in: true, token: token, remember: rem?}} when is_binary(token) ->
        conn
        |> put_resp_cookie(Accounts.cookie_name(), token, Accounts.session_cookie_opts(rem?))
        |> put_session(:wanaka_token, token)
        |> put_flash(:info, "Welcome to Wanaka Personal Financial!")
        |> redirect(to: "/overview")

      {:ok, _res} ->
        conn
        |> put_flash(:info, "Account created! Please check your email to verify your address before signing in.")
        |> redirect(to: "/login")

      {:error, :validation, fields} ->
        msg = fields |> Map.values() |> Enum.join(". ")
        conn |> put_flash(:error, msg) |> redirect(to: "/register")

      {:error, _, _, msg} ->
        conn |> put_flash(:error, msg) |> redirect(to: "/register")
    end
  end

  def logout(conn, _params) do
    conn = fetch_cookies(conn)
    Accounts.logout(conn.req_cookies[Accounts.cookie_name()])

    conn
    |> put_resp_cookie(Accounts.cookie_name(), "", Accounts.expired_cookie_opts())
    |> delete_session(:wanaka_token)
    |> redirect(to: "/")
  end
end
