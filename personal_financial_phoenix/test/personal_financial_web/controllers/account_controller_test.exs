defmodule PersonalFinancialWeb.AccountControllerTest do
  use PersonalFinancialWeb.ConnCase, async: false

  alias PersonalFinancial.Accounts.User
  alias PersonalFinancial.Repo

  test "GET /api/account/export returns attachment headers and user snapshot", %{conn: conn} do
    {user, _} = create_user_fixture()
    {token, _} = create_session_fixture(user)

    resp = conn |> with_session_cookie(token) |> get("/api/account/export")
    body = json_response(resp, 200)

    assert [disposition] = get_resp_header(resp, "content-disposition")
    assert disposition =~ "attachment; filename=\"wanaka-account-export-"
    assert get_resp_header(resp, "cache-control") == ["no-store"]

    assert body["schemaVersion"] == 1
    assert body["account"]["id"] == user.id
    assert body["preferences"] == %{"baseCurrency" => "USD", "equityAiProvider" => "anthropic", "equityAiModel" => nil}
    assert body["assets"] == []
  end

  test "two-step account deletion requires valid confirmation header and cascades", %{conn: conn} do
    {user, password} = create_user_fixture()
    {token, _} = create_session_fixture(user)

    # Missing confirmation header -> 403 DELETE_CONFIRMATION_REQUIRED
    resp_missing = conn |> with_session_cookie(token) |> delete("/api/account")
    assert json_response(resp_missing, 403)["errorCode"] == "DELETE_CONFIRMATION_REQUIRED"

    # Wrong password -> 422
    resp_bad_pw =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/account/delete-confirmation", %{"password" => "wrongpass"})

    assert resp_bad_pw.status == 422

    # Valid password -> confirmationToken
    resp_conf =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/account/delete-confirmation", %{"password" => password})

    %{"confirmationToken" => confirm_tok, "expiresAt" => _} = json_response(resp_conf, 200)

    # Delete account with header -> 200 and user deleted
    resp_del =
      build_conn()
      |> with_session_cookie(token)
      |> put_req_header("x-delete-confirmation", confirm_tok)
      |> delete("/api/account")

    assert json_response(resp_del, 200) == %{"ok" => true}
    assert Repo.get(User, user.id) == nil
  end
end
