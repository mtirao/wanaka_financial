defmodule PersonalFinancialWeb.AuthControllerTest do
  use PersonalFinancialWeb.ConnCase, async: false

  import Ecto.Query

  alias PersonalFinancial.Accounts
  alias PersonalFinancial.Accounts.{AuthToken, Session, User}
  alias PersonalFinancial.Repo

  test "GET /api/auth/config returns configured registration mode", %{conn: conn} do
    conn = get(conn, "/api/auth/config")

    assert %{
             "registrationMode" => "invite",
             "emailVerificationRequired" => false
           } = json_response(conn, 200)
  end

  test "login, me, logout, and invalid credentials flow", %{conn: conn} do
    {user, password} = create_user_fixture(%{username: "Ada@Example.com"})

    # Unauthenticated /me -> 401
    resp_unauth = get(conn, "/api/auth/me")
    assert %{"errorCode" => "UNAUTHORIZED"} = json_response(resp_unauth, 401)

    # Wrong password -> 401 INVALID_CREDENTIALS
    resp_bad =
      conn
      |> put_json_headers()
      |> post("/api/auth/login", %{"username" => "ada@example.com", "password" => "wrongpass"})

    assert %{"errorCode" => "INVALID_CREDENTIALS"} = json_response(resp_bad, 401)

    # Case-insensitive login via email key -> 200 + wanaka_session cookie
    resp_ok =
      conn
      |> put_json_headers()
      |> post("/api/auth/login", %{"email" => "ada@example.com", "password" => password, "rememberMe" => true})

    body = json_response(resp_ok, 200)
    assert body["user"]["id"] == user.id
    assert body["user"]["username"] == "Ada@Example.com"
    assert body["user"]["emailVerified"] == true

    token = resp_ok.resp_cookies[Accounts.cookie_name()].value
    assert is_binary(token) and byte_size(token) > 20
    assert resp_ok.resp_cookies[Accounts.cookie_name()].max_age > 0

    # Authenticated /me succeeds
    resp_me = build_conn() |> with_session_cookie(token) |> get("/api/auth/me")
    assert json_response(resp_me, 200)["user"]["id"] == user.id

    # Logout clears cookie and revokes session
    resp_logout = build_conn() |> with_session_cookie(token) |> put_json_headers() |> post("/api/auth/logout", %{})
    assert json_response(resp_logout, 200) == %{"ok" => true}
    assert resp_logout.resp_cookies[Accounts.cookie_name()].max_age == 0

    # Reusing revoked token fails with 401
    resp_after = build_conn() |> with_session_cookie(token) |> get("/api/auth/me")
    assert json_response(resp_after, 401)["errorCode"] == "UNAUTHORIZED"
  end

  test "disabled account returns 403 ACCOUNT_DISABLED after valid password", %{conn: conn} do
    {user, password} = create_user_fixture(%{status: "disabled"})

    resp =
      conn
      |> put_json_headers()
      |> post("/api/auth/login", %{"username" => user.username, "password" => password})

    assert %{"errorCode" => "ACCOUNT_DISABLED"} = json_response(resp, 403)
  end

  test "invite registration, duplicate email 409, and email verification", %{conn: conn} do
    {:ok, invite} = Accounts.create_invite(uses: 1)

    # Missing invite code -> 422
    resp_missing =
      conn
      |> put_json_headers()
      |> post("/api/auth/register", %{"email" => "new@example.com", "password" => "ValidPass123"})

    assert resp_missing.status == 422
    assert json_response(resp_missing, 422)["errorDetails"]["fields"]["inviteCode"] != nil

    # Valid invite -> 201 + signedIn true + cookie
    resp_reg =
      build_conn()
      |> put_json_headers()
      |> post("/api/auth/register", %{
        "email" => "NewUser@Example.com",
        "password" => "ValidPass123",
        "inviteCode" => invite.code
      })

    body = json_response(resp_reg, 201)
    assert body["user"]["username"] == "newuser@example.com"
    assert body["user"]["emailVerified"] == false
    assert body["signedIn"] == true
    assert is_binary(resp_reg.resp_cookies[Accounts.cookie_name()].value)

    # Exhausted invite -> 422
    resp_exhausted =
      build_conn()
      |> put_json_headers()
      |> post("/api/auth/register", %{
        "email" => "other@example.com",
        "password" => "ValidPass123",
        "inviteCode" => invite.code
      })

    assert resp_exhausted.status == 422

    # Duplicate email with another invite -> 409 EMAIL_ALREADY_REGISTERED
    {:ok, invite2} = Accounts.create_invite(uses: 1)

    resp_dup =
      build_conn()
      |> put_json_headers()
      |> post("/api/auth/register", %{
        "email" => "newuser@example.com",
        "password" => "ValidPass123",
        "inviteCode" => invite2.code
      })

    assert json_response(resp_dup, 409)["errorCode"] == "EMAIL_ALREADY_REGISTERED"

    # Manually insert a known verification token to test verify-email endpoint
    now = DateTime.utc_now()
    {v_tok, v_hash} = Accounts.new_session_token()

    %AuthToken{
      token_hash: v_hash,
      user_id: body["user"]["id"],
      purpose: "email_verification",
      expires_at: DateTime.add(now, 3600, :second),
      used_at: nil,
      created_at: now
    }
    |> Repo.insert!()

    resp_verify =
      build_conn()
      |> put_json_headers()
      |> post("/api/auth/verify-email", %{"token" => v_tok})

    assert json_response(resp_verify, 200) == %{"ok" => true}
    assert Repo.get!(User, body["user"]["id"]).email_verified_at != nil

    # Reusing verification token -> 400 INVALID_OR_EXPIRED_TOKEN
    resp_reuse =
      build_conn()
      |> put_json_headers()
      |> post("/api/auth/verify-email", %{"token" => v_tok})

    assert json_response(resp_reuse, 400)["errorCode"] == "INVALID_OR_EXPIRED_TOKEN"
  end

  test "change-password validates current password (422) and revokes all sessions", %{conn: conn} do
    {user, password} = create_user_fixture()
    {tok1, _} = create_session_fixture(user)
    {tok2, _} = create_session_fixture(user)

    # Wrong current password -> 422 (NOT 401)
    resp_wrong =
      conn
      |> with_session_cookie(tok1)
      |> put_json_headers()
      |> post("/api/auth/change-password", %{"currentPassword" => "WrongPass99", "newPassword" => "NewSecret999"})

    assert resp_wrong.status == 422
    assert json_response(resp_wrong, 422)["errorDetails"]["fields"]["currentPassword"] != nil

    # Correct change -> 200 and revokes both tok1 and tok2
    resp_ok =
      build_conn()
      |> with_session_cookie(tok1)
      |> put_json_headers()
      |> post("/api/auth/change-password", %{"currentPassword" => password, "newPassword" => "NewSecret999"})

    assert json_response(resp_ok, 200) == %{"ok" => true}
    assert Repo.all(from s in Session, where: s.user_id == ^user.id) == []

    # Old second session fails
    assert build_conn() |> with_session_cookie(tok2) |> get("/api/auth/me") |> json_response(401)

    # Login with new password succeeds
    resp_login =
      build_conn()
      |> put_json_headers()
      |> post("/api/auth/login", %{"username" => user.username, "password" => "NewSecret999"})

    assert json_response(resp_login, 200)["user"]["id"] == user.id
  end

  test "logout-all revokes every session for the user", %{conn: conn} do
    {user, _} = create_user_fixture()
    {tok1, _} = create_session_fixture(user)
    {tok2, _} = create_session_fixture(user)

    resp = conn |> with_session_cookie(tok1) |> put_json_headers() |> post("/api/auth/logout-all", %{})
    assert json_response(resp, 200) == %{"ok" => true}
    assert build_conn() |> with_session_cookie(tok2) |> get("/api/auth/me") |> json_response(401)
  end

  test "forgot-password is non-enumerating and reset-password updates password", %{conn: conn} do
    {user, _} = create_user_fixture(%{username: "reset@example.com"})

    # Unknown email still returns 200 {ok: true}
    assert conn
           |> put_json_headers()
           |> post("/api/auth/forgot-password", %{"email" => "nobody@example.com"})
           |> json_response(200) == %{"ok" => true}

    # Known email returns 200 {ok: true} and creates password_reset token
    assert build_conn()
           |> put_json_headers()
           |> post("/api/auth/forgot-password", %{"email" => "reset@example.com"})
           |> json_response(200) == %{"ok" => true}

    # Insert deterministic token to test reset endpoint
    now = DateTime.utc_now()
    {r_tok, r_hash} = Accounts.new_session_token()

    %AuthToken{
      token_hash: r_hash,
      user_id: user.id,
      purpose: "password_reset",
      expires_at: DateTime.add(now, 3600, :second),
      used_at: nil,
      created_at: now
    }
    |> Repo.insert!()

    assert build_conn()
           |> put_json_headers()
           |> post("/api/auth/reset-password", %{"token" => r_tok, "newPassword" => "BrandNewPass1!"})
           |> json_response(200) == %{"ok" => true}

    resp_login =
      build_conn()
      |> put_json_headers()
      |> post("/api/auth/login", %{"username" => "reset@example.com", "password" => "BrandNewPass1!"})

    assert json_response(resp_login, 200)["user"]["id"] == user.id
  end
end
