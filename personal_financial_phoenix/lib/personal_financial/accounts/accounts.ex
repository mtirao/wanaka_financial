defmodule PersonalFinancial.Accounts do
  @moduledoc """
  Authentication, cookie-session management, self-service account lifecycle
  (registration, email verification, password reset/change, sign-out everywhere,
  two-step account deletion), and CLI user/invite provisioning.
  """
  import Ecto.Query
  require Logger

  alias PersonalFinancial.Accounts.{AuthToken, InviteCode, Session, User}
  alias PersonalFinancial.{RateLimiter, Repo, Validation}
  alias PersonalFinancial.Profiles.Profile
  alias PersonalFinancial.Workers.EmailDeliveryWorker

  @cookie_name "wanaka_session"
  @invite_alphabet String.graphemes("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")

  def cookie_name, do: @cookie_name

  def session_config do
    cfg = Application.get_env(:personal_financial, :session, [])

    %{
      ttl_seconds: Keyword.get(cfg, :ttl_minutes, 60) * 60,
      remember_ttl_seconds: Keyword.get(cfg, :remember_days, 30) * 24 * 60 * 60,
      secure_cookie: Keyword.get(cfg, :secure_cookie, false),
      sliding_expiry: Keyword.get(cfg, :sliding_expiry, true)
    }
  end

  def auth_config do
    cfg = Application.get_env(:personal_financial, :auth, [])

    %{
      registration_mode: Keyword.get(cfg, :registration_mode, :invite),
      require_email_verification: Keyword.get(cfg, :require_email_verification, false),
      verify_token_ttl_seconds: Keyword.get(cfg, :verify_token_ttl_seconds, 24 * 60 * 60),
      reset_token_ttl_seconds: Keyword.get(cfg, :reset_token_ttl_seconds, 60 * 60),
      delete_token_ttl_seconds: Keyword.get(cfg, :delete_token_ttl_seconds, 5 * 60)
    }
  end

  def rate_limit_config do
    cfg = Application.get_env(:personal_financial, :rate_limit, [])

    %{
      enabled: Keyword.get(cfg, :enabled, true),
      auth_window_seconds: max(1, Keyword.get(cfg, :auth_window_seconds, 900)),
      login_account_max: Keyword.get(cfg, :login_account_max, 10)
    }
  end

  # ------------------------------------------------------------------ Tokens & Cookies

  @spec new_session_token() :: {String.t(), String.t()}
  def new_session_token do
    token = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)
    {token, hash_token(token)}
  end

  @spec hash_token(String.t()) :: String.t()
  def hash_token(token) when is_binary(token) do
    :crypto.hash(:sha256, token) |> Base.encode16(case: :lower)
  end

  def session_cookie_opts(remember?) do
    cfg = session_config()

    base = [
      path: "/",
      http_only: true,
      same_site: "Lax",
      secure: cfg.secure_cookie
    ]

    if remember? do
      Keyword.put(base, :max_age, cfg.remember_ttl_seconds)
    else
      base
    end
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
  end

  @doc """
  Throttled sliding expiry calculation matching `Session.nextSlidingExpiry`.
  """
  @spec next_sliding_expiry(map(), DateTime.t(), DateTime.t()) :: DateTime.t() | nil
  def next_sliding_expiry(cfg, now, current_expires_at) do
    remaining = DateTime.diff(current_expires_at, now, :second)

    cond do
      not cfg.sliding_expiry ->
        nil

      remaining <= 0 ->
        nil

      remaining > cfg.ttl_seconds ->
        if remaining < div(cfg.remember_ttl_seconds, 2) do
          DateTime.add(now, cfg.remember_ttl_seconds, :second)
        else
          nil
        end

      true ->
        if remaining < div(cfg.ttl_seconds, 2) do
          DateTime.add(now, cfg.ttl_seconds, :second)
        else
          nil
        end
    end
  end

  @spec authenticate_session_token(String.t() | nil, DateTime.t()) :: {:ok, map()} | :error
  def authenticate_session_token(token, now \\ DateTime.utc_now())

  def authenticate_session_token(token, now) when is_binary(token) and token != "" do
    token_hash = hash_token(token)

    query =
      from s in Session,
        join: u in User,
        on: u.id == s.user_id,
        where: s.token_hash == ^token_hash and s.expires_at > ^now and u.status == "enabled",
        select: {s, u}

    case Repo.one(query) do
      {%Session{} = sess, %User{} = user} ->
        cfg = session_config()

        if new_exp = next_sliding_expiry(cfg, now, sess.expires_at) do
          from(s in Session, where: s.token_hash == ^token_hash)
          |> Repo.update_all(set: [expires_at: new_exp])
        end

        {:ok,
         %{
           user_id: user.id,
           username: user.username,
           email_verified: not is_nil(user.email_verified_at),
           token_hash: token_hash
         }}

      nil ->
        :error
    end
  end

  def authenticate_session_token(_, _), do: :error

  # ------------------------------------------------------------------ Auth flows

  def get_user(user_id) when is_binary(user_id), do: Repo.get(User, user_id)

  def find_user_by_username(raw_name) when is_binary(raw_name) do
    lower = raw_name |> String.trim() |> String.downcase()
    Repo.one(from u in User, where: fragment("lower(?)", u.username) == ^lower)
  end

  def login(username_or_email, password, remember_me \\ false) do
    name = String.trim(username_or_email || "")
    pass = password || ""
    rl_cfg = rate_limit_config()
    acct_key = "login-acct:#{String.downcase(name)}"
    acct_limit_active? = rl_cfg.enabled and rl_cfg.login_account_max > 0

    with :ok <- check_non_empty_creds(name, pass),
         :ok <- check_account_rate_limit(acct_limit_active?, acct_key, rl_cfg),
         {:ok, %User{} = user} <- verify_credentials(name, pass, acct_limit_active?, acct_key, rl_cfg),
         :ok <- check_account_status(user),
         :ok <- check_email_verified(user) do
      now = DateTime.utc_now()
      sess_cfg = session_config()
      remember? = remember_me == true
      lifetime = if remember?, do: sess_cfg.remember_ttl_seconds, else: sess_cfg.ttl_seconds
      {token, token_hash} = new_session_token()

      Repo.delete_all(from s in Session, where: s.expires_at <= ^now)

      %Session{
        token_hash: token_hash,
        user_id: user.id,
        created_at: now,
        expires_at: DateTime.add(now, lifetime, :second)
      }
      |> Repo.insert!()

      {:ok, %{user: user_dto(user), token: token, remember: remember?}}
    end
  end

  defp check_non_empty_creds("", _), do: invalid_credentials()
  defp check_non_empty_creds(_, ""), do: invalid_credentials()
  defp check_non_empty_creds(_, _), do: :ok

  defp check_account_rate_limit(false, _key, _cfg), do: :ok

  defp check_account_rate_limit(true, key, cfg) do
    rule = %{max_requests: cfg.login_account_max, window_seconds: cfg.auth_window_seconds}

    case RateLimiter.check_exceeded(key, rule) do
      {:allowed, _} ->
        :ok

      {:exceeded, retry_after} ->
        {:error, :rate_limited, "Too many failed sign-in attempts. Please try again later.", retry_after}
    end
  end

  defp verify_credentials(name, password, acct_limit_active?, acct_key, rl_cfg) do
    case find_user_by_username(name) do
      %User{} = user ->
        if Bcrypt.verify_pass(password, user.password_hash) do
          if acct_limit_active?, do: RateLimiter.reset_key(acct_key)
          {:ok, user}
        else
          if acct_limit_active?, do: RateLimiter.record_hit(acct_key, rl_cfg.auth_window_seconds)
          invalid_credentials()
        end

      nil ->
        Bcrypt.no_user_verify()
        if acct_limit_active?, do: RateLimiter.record_hit(acct_key, rl_cfg.auth_window_seconds)
        invalid_credentials()
    end
  end

  defp check_account_status(%User{status: "enabled"}), do: :ok
  defp check_account_status(_), do: {:error, 403, "ACCOUNT_DISABLED", "This account is disabled."}

  defp check_email_verified(%User{email_verified_at: nil}) do
    if auth_config().require_email_verification do
      {:error, 403, "EMAIL_NOT_VERIFIED", "Please verify your email address before signing in."}
    else
      :ok
    end
  end

  defp check_email_verified(_), do: :ok

  defp invalid_credentials do
    {:error, 401, "INVALID_CREDENTIALS", "Username or password is incorrect."}
  end

  def register(%{email: raw_email, password: password, invite_code: raw_invite, remember_me: remember_me}) do
    cfg = auth_config()

    if cfg.registration_mode == :closed do
      {:error, 403, "REGISTRATION_CLOSED", "Self-service registration is currently closed."}
    else
      checks = [
        Validation.email_address("email", raw_email),
        Validation.password_field("password", password),
        if cfg.registration_mode == :invite do
          present? = is_binary(raw_invite) and String.trim(raw_invite) != ""
          Validation.check(present?, "inviteCode", "An invite code is required to register")
        end
      ]

      with :ok <- Validation.run_checks(checks) do
        clean_email = raw_email |> String.trim() |> String.downcase()
        invite_code = if cfg.registration_mode == :invite, do: String.trim(raw_invite), else: nil
        pw_hash = Bcrypt.hash_pwd_salt(password)
        uid = Ecto.UUID.generate()
        now = DateTime.utc_now()
        {verify_token, verify_hash} = new_session_token()
        sess_cfg = session_config()
        remember? = remember_me == true
        lifetime = if remember?, do: sess_cfg.remember_ttl_seconds, else: sess_cfg.ttl_seconds

        {sess_token, sess_row} =
          if cfg.require_email_verification do
            {nil, nil}
          else
            {tok, h} = new_session_token()

            {tok,
             %Session{
               token_hash: h,
               user_id: uid,
               created_at: now,
               expires_at: DateTime.add(now, lifetime, :second)
             }}
          end

        tx_result =
          Repo.transaction(fn ->
            if invite_code do
              {updated, _} =
                from(ic in InviteCode,
                  where:
                    ic.code == ^invite_code and
                      is_nil(ic.revoked_at) and
                      (is_nil(ic.expires_at) or ic.expires_at > ^now) and
                      ic.uses_count < ic.max_uses
                )
                |> Repo.update_all(inc: [uses_count: 1])

              if updated == 0, do: Repo.rollback(:invalid_invite)
            end

            if Repo.exists?(from u in User, where: fragment("lower(?)", u.username) == ^clean_email) do
              Repo.rollback(:email_taken)
            end

            user =
              %User{
                id: uid,
                username: clean_email,
                password_hash: pw_hash,
                status: "enabled",
                email_verified_at: nil,
                created_at: now
              }
              |> Repo.insert!()

            %AuthToken{
              token_hash: verify_hash,
              user_id: uid,
              purpose: "email_verification",
              expires_at: DateTime.add(now, cfg.verify_token_ttl_seconds, :second),
              used_at: nil,
              created_at: now
            }
            |> Repo.insert!()

            if sess_row, do: Repo.insert!(sess_row)

            user
          end)

        case tx_result do
          {:error, :email_taken} ->
            {:error, 409, "EMAIL_ALREADY_REGISTERED", "An account with this email already exists."}

          {:error, :invalid_invite} ->
            {:error, :validation, %{"inviteCode" => "Invalid, expired, or already used invite code"}}

          {:ok, %User{} = saved_user} ->
            deliver_or_enqueue_email("verification", %{"to" => saved_user.username, "token" => verify_token})

            {:ok,
             %{
               user: user_dto(saved_user),
               email_verification_required: cfg.require_email_verification,
               signed_in: not is_nil(sess_token),
               token: sess_token,
               remember: remember?
             }}
        end
      end
    end
  end

  def verify_email(raw_token) do
    tok = String.trim(raw_token || "")

    if tok == "" do
      {:error, 400, "INVALID_OR_EXPIRED_TOKEN", "This verification link is invalid or has expired."}
    else
      now = DateTime.utc_now()
      tok_hash = hash_token(tok)

      result =
        Repo.transaction(fn ->
          case Repo.one(
                 from t in AuthToken,
                   where:
                     t.token_hash == ^tok_hash and
                       t.purpose == "email_verification" and
                       is_nil(t.used_at) and
                       t.expires_at > ^now
               ) do
            nil ->
              Repo.rollback(:invalid_token)

            %AuthToken{user_id: uid} ->
              from(t in AuthToken, where: t.token_hash == ^tok_hash)
              |> Repo.update_all(set: [used_at: now])

              from(u in User, where: u.id == ^uid and is_nil(u.email_verified_at))
              |> Repo.update_all(set: [email_verified_at: now])

              uid
          end
        end)

      case result do
        {:ok, _uid} -> :ok
        {:error, :invalid_token} -> {:error, 400, "INVALID_OR_EXPIRED_TOKEN", "This verification link is invalid or has expired."}
      end
    end
  end

  def resend_verification(%{user_id: uid, username: uname, email_verified: verified?}) do
    if verified? do
      :ok
    else
      case resolve_user_email(uid, uname) do
        nil ->
          {:error, 422, "NO_EMAIL_ON_ACCOUNT", "Add an email address in your profile before requesting verification."}

        recipient ->
          cfg = auth_config()
          now = DateTime.utc_now()
          {tok, tok_hash} = new_session_token()

          replace_auth_token(uid, "email_verification", tok_hash, DateTime.add(now, cfg.verify_token_ttl_seconds, :second), now)
          deliver_or_enqueue_email("verification", %{"to" => recipient, "token" => tok})
          :ok
      end
    end
  end

  def forgot_password(raw_email) do
    with :ok <- Validation.run_checks([Validation.email_address("email", raw_email)]) do
      clean = raw_email |> String.trim() |> String.downcase()

      user_match =
        Repo.one(
          from u in User,
            left_join: p in Profile,
            on: p.user_id == u.id,
            where:
              u.status == "enabled" and
                (fragment("lower(?)", u.username) == ^clean or fragment("lower(?)", p.email) == ^clean),
            limit: 1,
            select: {u, p.email}
        )

      case user_match do
        nil ->
          :ok

        {%User{} = user, prof_email} ->
          recipient =
            if String.contains?(user.username, "@") do
              user.username
            else
              prof_email || String.trim(raw_email)
            end

          cfg = auth_config()
          now = DateTime.utc_now()
          {tok, tok_hash} = new_session_token()

          replace_auth_token(user.id, "password_reset", tok_hash, DateTime.add(now, cfg.reset_token_ttl_seconds, :second), now)
          deliver_or_enqueue_email("password_reset", %{"to" => recipient, "token" => tok})
          :ok
      end
    end
  end

  def reset_password(raw_token, new_password) do
    checks = [
      Validation.require_text("token", 256, raw_token),
      Validation.password_field("newPassword", new_password)
    ]

    with :ok <- Validation.run_checks(checks) do
      now = DateTime.utc_now()
      tok_hash = hash_token(String.trim(raw_token))
      new_hash = Bcrypt.hash_pwd_salt(new_password)

      result =
        Repo.transaction(fn ->
          case Repo.one(
                 from t in AuthToken,
                   where:
                     t.token_hash == ^tok_hash and
                       t.purpose == "password_reset" and
                       is_nil(t.used_at) and
                       t.expires_at > ^now
               ) do
            nil ->
              Repo.rollback(:invalid_token)

            %AuthToken{user_id: uid} ->
              from(t in AuthToken, where: t.token_hash == ^tok_hash)
              |> Repo.update_all(set: [used_at: now])

              from(u in User, where: u.id == ^uid)
              |> Repo.update_all(set: [password_hash: new_hash])

              from(s in Session, where: s.user_id == ^uid)
              |> Repo.delete_all()

              uid
          end
        end)

      case result do
        {:ok, uid} ->
          notify_password_changed(uid)
          :ok

        {:error, :invalid_token} ->
          {:error, 400, "INVALID_OR_EXPIRED_TOKEN", "This password reset link is invalid or has expired."}
      end
    end
  end

  def change_password(user_id, current_password, new_password) do
    checks = [
      Validation.require_text("currentPassword", 128, current_password),
      Validation.password_field("newPassword", new_password)
    ]

    with :ok <- Validation.run_checks(checks),
         %User{} = user <- Repo.get(User, user_id) || {:error, :unauthorized},
         :ok <-
           Validation.run_checks([
             Validation.check(
               Bcrypt.verify_pass(current_password, user.password_hash),
               "currentPassword",
               "Current password is incorrect"
             )
           ]),
         :ok <-
           Validation.run_checks([
             Validation.check(
               new_password != current_password,
               "newPassword",
               "New password must be different from your current password"
             )
           ]) do
      new_hash = Bcrypt.hash_pwd_salt(new_password)

      Repo.transaction(fn ->
        from(u in User, where: u.id == ^user_id)
        |> Repo.update_all(set: [password_hash: new_hash])

        from(s in Session, where: s.user_id == ^user_id)
        |> Repo.delete_all()
      end)

      notify_password_changed(user_id)
      :ok
    end
  end

  def logout(token) when is_binary(token) and token != "" do
    token_hash = hash_token(token)
    from(s in Session, where: s.token_hash == ^token_hash) |> Repo.delete_all()
    :ok
  end

  def logout(_), do: :ok

  def logout_all(user_id) when is_binary(user_id) do
    from(s in Session, where: s.user_id == ^user_id) |> Repo.delete_all()
    :ok
  end

  def request_delete_confirmation(user_id, password) do
    with :ok <- Validation.run_checks([Validation.require_text("password", 128, password)]),
         %User{} = user <- Repo.get(User, user_id) || {:error, :unauthorized},
         :ok <-
           Validation.run_checks([
             Validation.check(
               Bcrypt.verify_pass(password, user.password_hash),
               "password",
               "Password is incorrect"
             )
           ]) do
      cfg = auth_config()
      now = DateTime.utc_now()
      expires_at = DateTime.add(now, cfg.delete_token_ttl_seconds, :second)
      {tok, tok_hash} = new_session_token()

      replace_auth_token(user_id, "delete_account", tok_hash, expires_at, now)
      {:ok, %{confirmationToken: tok, expiresAt: DateTime.to_iso8601(expires_at)}}
    end
  end

  def delete_account(user_id, raw_confirm_token) do
    tok = String.trim(raw_confirm_token || "")

    if tok == "" do
      {:error, 403, "DELETE_CONFIRMATION_REQUIRED", "Confirm your password before deleting your account."}
    else
      now = DateTime.utc_now()
      tok_hash = hash_token(tok)

      result =
        Repo.transaction(fn ->
          case Repo.one(
                 from t in AuthToken,
                   where:
                     t.token_hash == ^tok_hash and
                       t.user_id == ^user_id and
                       t.purpose == "delete_account" and
                       is_nil(t.used_at) and
                       t.expires_at > ^now
               ) do
            nil ->
              Repo.rollback(:invalid_confirmation)

            %AuthToken{} ->
              from(t in AuthToken, where: t.token_hash == ^tok_hash)
              |> Repo.update_all(set: [used_at: now])

              # Delete shopping_lists first so ON DELETE RESTRICT on
              # shopping_lists.store_id and shopping_list_items.product_id
              # never blocks the users -> stores / products cascade.
              from(sl in "shopping_lists", where: sl.user_id == ^user_id)
              |> Repo.delete_all()

              from(u in User, where: u.id == ^user_id)
              |> Repo.delete_all()

              :deleted
          end
        end)

      case result do
        {:ok, :deleted} ->
          :ok

        {:error, :invalid_confirmation} ->
          {:error, 403, "INVALID_DELETE_CONFIRMATION",
           "Account deletion confirmation is invalid or has expired. Please try again."}
      end
    end
  end

  # ------------------------------------------------------------------ CLI / Admin

  def create_user(username, password) when is_binary(username) and is_binary(password) do
    clean = String.trim(username)

    cond do
      clean == "" -> {:error, "Username cannot be empty."}
      String.length(password) < 8 -> {:error, "The password must have at least 8 characters."}
      Repo.exists?(from u in User, where: fragment("lower(?)", u.username) == ^String.downcase(clean)) ->
        {:error, "A user named #{clean} already exists (usernames ignore case)."}

      true ->
        now = DateTime.utc_now()
        uid = Ecto.UUID.generate()

        user =
          %User{
            id: uid,
            username: clean,
            password_hash: Bcrypt.hash_pwd_salt(password),
            status: "enabled",
            email_verified_at: now,
            created_at: now
          }
          |> Repo.insert!()

        {:ok, user}
    end
  end

  def change_user_password(username, password) when is_binary(username) and is_binary(password) do
    cond do
      String.length(password) < 8 ->
        {:error, "The password must have at least 8 characters."}

      true ->
        case find_user_by_username(username) do
          nil ->
            {:error, "No user named #{username}"}

          %User{id: uid} ->
            new_hash = Bcrypt.hash_pwd_salt(password)

            Repo.transaction(fn ->
              from(u in User, where: u.id == ^uid) |> Repo.update_all(set: [password_hash: new_hash])
              from(s in Session, where: s.user_id == ^uid) |> Repo.delete_all()
            end)

            :ok
        end
    end
  end

  def create_invite(opts \\ []) do
    max_uses = Keyword.get(opts, :uses, 1)
    days = Keyword.get(opts, :days)
    note = Keyword.get(opts, :note)
    code = Keyword.get(opts, :code) || generate_readable_invite_code()
    now = DateTime.utc_now()
    expires_at = if days, do: DateTime.add(now, days * 86_400, :second), else: nil

    invite =
      %InviteCode{
        code: code,
        max_uses: max_uses,
        uses_count: 0,
        expires_at: expires_at,
        revoked_at: nil,
        note: note,
        created_by: nil,
        created_at: now
      }
      |> Repo.insert!()

    {:ok, invite}
  end

  def list_invites do
    Repo.all(from ic in InviteCode, order_by: [desc: ic.created_at])
  end

  def revoke_invite(code) when is_binary(code) do
    now = DateTime.utc_now()

    case from(ic in InviteCode, where: ic.code == ^code and is_nil(ic.revoked_at))
         |> Repo.update_all(set: [revoked_at: now]) do
      {0, _} -> {:error, "No active invite code matching #{code}"}
      {_, _} -> :ok
    end
  end

  def generate_readable_invite_code do
    len = length(@invite_alphabet)

    chars =
      for <<b <- :crypto.strong_rand_bytes(8)>> do
        Enum.at(@invite_alphabet, rem(b, len))
      end

    {p1, p2} = Enum.split(chars, 4)
    "WNK-#{Enum.join(p1)}-#{Enum.join(p2)}"
  end

  def user_dto(%User{} = u) do
    %{
      id: u.id,
      username: u.username,
      emailVerified: not is_nil(u.email_verified_at)
    }
  end

  # ------------------------------------------------------------------ Helpers

  defp replace_auth_token(user_id, purpose, token_hash, expires_at, now) do
    Repo.transaction(fn ->
      from(t in AuthToken,
        where: t.user_id == ^user_id and t.purpose == ^purpose and is_nil(t.used_at)
      )
      |> Repo.update_all(set: [used_at: now])

      %AuthToken{
        token_hash: token_hash,
        user_id: user_id,
        purpose: purpose,
        expires_at: expires_at,
        used_at: nil,
        created_at: now
      }
      |> Repo.insert!()
    end)
  end

  defp resolve_user_email(user_id, username) do
    if String.contains?(username, "@") do
      username
    else
      case Repo.get(Profile, user_id) do
        %Profile{email: email} when is_binary(email) ->
          trimmed = String.trim(email)
          if String.contains?(trimmed, "@"), do: trimmed, else: nil

        _ ->
          nil
      end
    end
  end

  defp notify_password_changed(user_id) do
    case Repo.get(User, user_id) do
      %User{username: uname} ->
        if addr = resolve_user_email(user_id, uname) do
          deliver_or_enqueue_email("password_changed", %{"to" => addr})
        end

      nil ->
        :ok
    end
  end

  defp deliver_or_enqueue_email(kind, args) do
    case EmailDeliveryWorker.enqueue(kind, args) do
      {:ok, _job} ->
        :ok

      {:error, reason} ->
        Logger.warning("[Accounts] Oban email enqueue failed (#{inspect(reason)}); sending inline")
        EmailDeliveryWorker.perform(%Oban.Job{args: Map.put(args, "kind", kind)})
    end
  end
end
