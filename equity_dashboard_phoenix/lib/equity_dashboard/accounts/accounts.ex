defmodule EquityDashboard.Accounts do
  @moduledoc """
  Shared Wanaka authentication & cookie-session verification against the
  `users` and `sessions` tables.

  Uses the exact same `Bcrypt` password hashes, `SHA-256` session token hashes,
  and `wanaka_session` cookie format as `personal_financial_phoenix`.
  """
  import Ecto.Query

  alias EquityDashboard.Accounts.{Profile, Session, User}
  alias EquityDashboard.Repo

  @cookie_name "wanaka_session"

  def cookie_name, do: @cookie_name

  def session_config do
    cfg = Application.get_env(:equity_dashboard, :session, [])

    %{
      ttl_seconds: Keyword.get(cfg, :ttl_minutes, 60) * 60,
      remember_ttl_seconds: Keyword.get(cfg, :remember_days, 30) * 24 * 60 * 60,
      secure_cookie: Keyword.get(cfg, :secure_cookie, false),
      sliding_expiry: Keyword.get(cfg, :sliding_expiry, true),
      cookie_domain: Keyword.get(cfg, :cookie_domain)
    }
  end

  def new_session_token do
    token = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)
    {token, hash_token(token)}
  end

  def hash_token(token) when is_binary(token) do
    :crypto.hash(:sha256, token) |> Base.encode16(case: :lower)
  end

  def session_cookie_opts(remember?) do
    cfg = session_config()

    [
      path: "/",
      http_only: true,
      same_site: "Lax",
      secure: cfg.secure_cookie
    ]
    |> maybe_put_domain(cfg.cookie_domain)
    |> then(fn opts ->
      if remember?, do: Keyword.put(opts, :max_age, cfg.remember_ttl_seconds), else: opts
    end)
  end

  def expired_cookie_opts do
    cfg = session_config()

    [
      path: "/",
      http_only: true,
      same_site: "Lax",
      secure: cfg.secure_cookie,
      max_age: 0
    ]
    |> maybe_put_domain(cfg.cookie_domain)
  end

  defp maybe_put_domain(opts, nil), do: opts
  defp maybe_put_domain(opts, ""), do: opts
  defp maybe_put_domain(opts, domain), do: Keyword.put(opts, :domain, domain)

  def login(username, password, remember? \\ false)
      when is_binary(username) and is_binary(password) do
    norm = username |> String.trim() |> String.downcase()

    if norm == "" or password == "" do
      {:error, :invalid_credentials, "Incorrect username or password."}
    else
      user = Repo.one(from u in User, where: fragment("lower(?)", u.username) == ^norm)

      case user do
        nil ->
          Bcrypt.no_user_verify()
          {:error, :invalid_credentials, "Incorrect username or password."}

        %User{status: "disabled"} ->
          {:error, :account_disabled, "This account has been disabled."}

        %User{} = u ->
          if Bcrypt.verify_pass(password, u.password_hash) do
            {token, token_hash} = new_session_token()
            cfg = session_config()
            now = DateTime.utc_now()
            ttl = if remember?, do: cfg.remember_ttl_seconds, else: cfg.ttl_seconds
            expires_at = DateTime.add(now, ttl, :second)

            %Session{
              token_hash: token_hash,
              user_id: u.id,
              created_at: now,
              expires_at: expires_at
            }
            |> Repo.insert!()

            {:ok, %{token: token, remember: remember?, user: u}}
          else
            {:error, :invalid_credentials, "Incorrect username or password."}
          end
      end
    end
  end

  def authenticate_session_token(token) when is_binary(token) and byte_size(token) > 0 do
    token_hash = hash_token(token)
    now = DateTime.utc_now()

    query =
      from s in Session,
        join: u in User,
        on: u.id == s.user_id,
        where: s.token_hash == ^token_hash and s.expires_at > ^now and u.status == "enabled",
        select: {s, u}

    case Repo.one(query) do
      nil ->
        :error

      {session, user} ->
        maybe_extend_session(session, now)

        {:ok,
         %{
           user_id: user.id,
           username: user.username,
           email_verified: not is_nil(user.email_verified_at)
         }}
    end
  end

  def authenticate_session_token(_), do: :error

  def logout(token) when is_binary(token) and byte_size(token) > 0 do
    token_hash = hash_token(token)
    Repo.delete_all(from s in Session, where: s.token_hash == ^token_hash)
    :ok
  end

  def logout(_), do: :ok

  def get_profile(user_id) when is_binary(user_id) do
    Repo.get(Profile, user_id)
  end

  defp maybe_extend_session(%Session{} = s, now) do
    cfg = session_config()
    remaining = DateTime.diff(s.expires_at, now, :second)

    next_exp =
      cond do
        not cfg.sliding_expiry -> nil
        remaining <= 0 -> nil
        remaining > cfg.ttl_seconds and remaining < div(cfg.remember_ttl_seconds, 2) ->
          DateTime.add(now, cfg.remember_ttl_seconds, :second)
        remaining <= cfg.ttl_seconds and remaining < div(cfg.ttl_seconds, 2) ->
          DateTime.add(now, cfg.ttl_seconds, :second)
        true -> nil
      end

    if next_exp do
      Repo.update_all(
        from(x in Session, where: x.token_hash == ^s.token_hash),
        set: [expires_at: next_exp]
      )
    end
  end
end
