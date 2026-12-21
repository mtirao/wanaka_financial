defmodule PersonalFinancialWeb.AuthController do
  use PersonalFinancialWeb, :controller

  alias PersonalFinancial.Accounts

  def config(conn, _params) do
    cfg = Accounts.auth_config()

    json(conn, %{
      registrationMode: Atom.to_string(cfg.registration_mode),
      emailVerificationRequired: cfg.require_email_verification
    })
  end

  def login(conn, params) do
    with {:ok, %{username: username, password: password, remember_me: remember_me}} <- parse_login(params),
         {:ok, %{user: user, token: token, remember: remember?}} <- Accounts.login(username, password, remember_me) do
      conn
      |> put_resp_cookie(Accounts.cookie_name(), token, Accounts.session_cookie_opts(remember?))
      |> json(%{user: user})
    end
  end

  def register(conn, params) do
    with {:ok, req} <- parse_register(params),
         {:ok, res} <- Accounts.register(req) do
      conn =
        if res.token do
          put_resp_cookie(conn, Accounts.cookie_name(), res.token, Accounts.session_cookie_opts(res.remember))
        else
          conn
        end

      conn
      |> put_status(201)
      |> json(%{
        user: res.user,
        emailVerificationRequired: res.email_verification_required,
        signedIn: res.signed_in
      })
    end
  end

  def verify_email(conn, %{"token" => token}) when is_binary(token) do
    with :ok <- Accounts.verify_email(token) do
      json(conn, %{ok: true})
    end
  end

  def verify_email(_conn, _params), do: {:error, :bad_request, "key \"token\" must be a string"}

  def resend_verification(conn, _params) do
    with :ok <- Accounts.resend_verification(conn.assigns.current_user) do
      json(conn, %{ok: true})
    end
  end

  def forgot_password(conn, %{"email" => email}) when is_binary(email) do
    with :ok <- Accounts.forgot_password(email) do
      json(conn, %{ok: true})
    end
  end

  def forgot_password(_conn, _params), do: {:error, :bad_request, "key \"email\" must be a string"}

  def reset_password(conn, %{"token" => token, "newPassword" => new_password})
      when is_binary(token) and is_binary(new_password) do
    with :ok <- Accounts.reset_password(token, new_password) do
      json(conn, %{ok: true})
    end
  end

  def reset_password(_conn, _params) do
    {:error, :bad_request, "keys \"token\" and \"newPassword\" must be strings"}
  end

  def change_password(conn, %{"currentPassword" => current_pw, "newPassword" => new_pw})
      when is_binary(current_pw) and is_binary(new_pw) do
    with :ok <- Accounts.change_password(conn.assigns.current_user.user_id, current_pw, new_pw) do
      conn
      |> put_resp_cookie(Accounts.cookie_name(), "", Accounts.expired_cookie_opts())
      |> json(%{ok: true})
    end
  end

  def change_password(_conn, _params) do
    {:error, :bad_request, "keys \"currentPassword\" and \"newPassword\" must be strings"}
  end

  def logout(conn, _params) do
    conn = fetch_cookies(conn)
    Accounts.logout(conn.req_cookies[Accounts.cookie_name()])

    conn
    |> put_resp_cookie(Accounts.cookie_name(), "", Accounts.expired_cookie_opts())
    |> json(%{ok: true})
  end

  def logout_all(conn, _params) do
    Accounts.logout_all(conn.assigns.current_user.user_id)

    conn
    |> put_resp_cookie(Accounts.cookie_name(), "", Accounts.expired_cookie_opts())
    |> json(%{ok: true})
  end

  def me(conn, _params) do
    cu = conn.assigns.current_user

    json(conn, %{
      user: %{
        id: cu.user_id,
        username: cu.username,
        emailVerified: cu.email_verified
      }
    })
  end

  # ------------------------------------------------------------------ Parsing

  defp parse_login(%{"password" => password} = params) when is_binary(password) do
    username = Map.get(params, "username")
    email = Map.get(params, "email")
    remember_me = Map.get(params, "rememberMe")

    cond do
      not (is_nil(username) or is_binary(username)) ->
        {:error, :bad_request, "key \"username\" must be a string"}

      not (is_nil(email) or is_binary(email)) ->
        {:error, :bad_request, "key \"email\" must be a string"}

      not (is_nil(remember_me) or is_boolean(remember_me)) ->
        {:error, :bad_request, "key \"rememberMe\" must be a boolean"}

      true ->
        resolved = non_blank(username) || non_blank(email) || ""
        {:ok, %{username: resolved, password: password, remember_me: remember_me == true}}
    end
  end

  defp parse_login(_), do: {:error, :bad_request, "key \"password\" must be a string"}

  defp parse_register(%{"email" => email, "password" => password} = params)
       when is_binary(email) and is_binary(password) do
    invite_code = Map.get(params, "inviteCode")
    remember_me = Map.get(params, "rememberMe")

    cond do
      not (is_nil(invite_code) or is_binary(invite_code)) ->
        {:error, :bad_request, "key \"inviteCode\" must be a string"}

      not (is_nil(remember_me) or is_boolean(remember_me)) ->
        {:error, :bad_request, "key \"rememberMe\" must be a boolean"}

      true ->
        {:ok,
         %{
           email: email,
           password: password,
           invite_code: invite_code,
           remember_me: remember_me == true
         }}
    end
  end

  defp parse_register(_) do
    {:error, :bad_request, "keys \"email\" and \"password\" must be strings"}
  end

  defp non_blank(val) when is_binary(val) do
    trimmed = String.trim(val)
    if trimmed == "", do: nil, else: trimmed
  end

  defp non_blank(_), do: nil
end
