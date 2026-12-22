defmodule PersonalFinancialWeb.ProfileAndPreferencesTest do
  use PersonalFinancialWeb.ConnCase, async: false

  test "profile CRUD uses lowercase keys and returns 404/204/409/422", %{conn: conn} do
    {user, _} = create_user_fixture()
    {token, _} = create_session_fixture(user)

    # Initially 404 PROFILE_NOT_FOUND
    assert conn |> with_session_cookie(token) |> get("/api/profile") |> json_response(404)
           |> Map.get("errorCode") == "PROFILE_NOT_FOUND"

    # Missing required key -> 400 INVALID_REQUEST_BODY
    resp_bad =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/profile", %{"firstname" => "Ada"})

    assert json_response(resp_bad, 400)["errorCode"] == "INVALID_REQUEST_BODY"

    # Over-length field -> 422 VALIDATION_FAILED
    resp_long =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/profile", valid_profile_payload(%{"city" => String.duplicate("x", 201)}))

    assert json_response(resp_long, 422)["errorDetails"]["fields"]["city"] != nil

    # Create -> 204
    resp_create =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/profile", valid_profile_payload())

    assert resp_create.status == 204

    # Duplicate POST -> 409 PROFILE_ALREADY_EXISTS
    resp_dup =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/profile", valid_profile_payload())

    assert json_response(resp_dup, 409)["errorCode"] == "PROFILE_ALREADY_EXISTS"

    # GET returns lowercase keys
    body = build_conn() |> with_session_cookie(token) |> get("/api/profile") |> json_response(200)
    assert body["firstname"] == "Ada"
    assert body["cellphone"] == "+1 555-0100"

    # PUT replaces -> 204
    resp_put =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> put("/api/profile", valid_profile_payload(%{"city" => "Zurich"}))

    assert resp_put.status == 204

    updated = build_conn() |> with_session_cookie(token) |> get("/api/profile") |> json_response(200)
    assert updated["city"] == "Zurich"
  end

  test "preferences defaults to USD and supports PUT and PATCH including AI provider", %{conn: conn} do
    {user, _} = create_user_fixture()
    {token, _} = create_session_fixture(user)

    assert conn |> with_session_cookie(token) |> get("/api/preferences") |> json_response(200) ==
             %{"baseCurrency" => "USD", "equityAiProvider" => "anthropic", "equityAiModel" => nil}

    # Invalid currency code -> 422
    resp_bad =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> put("/api/preferences", %{"baseCurrency" => "us"})

    assert json_response(resp_bad, 422)["errorCode"] == "VALIDATION_FAILED"

    # Invalid AI provider -> 422
    resp_bad_ai =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> patch("/api/preferences", %{"equityAiProvider" => "openai"})

    assert json_response(resp_bad_ai, 422)["errorCode"] == "VALIDATION_FAILED"

    # PUT EUR (backward-compatible payload without AI fields preserves default)
    assert build_conn()
           |> with_session_cookie(token)
           |> put_json_headers()
           |> put("/api/preferences", %{"baseCurrency" => "EUR"})
           |> json_response(200) == %{"baseCurrency" => "EUR", "equityAiProvider" => "anthropic", "equityAiModel" => nil}

    # Empty PATCH preserves EUR
    assert build_conn()
           |> with_session_cookie(token)
           |> put_json_headers()
           |> patch("/api/preferences", %{})
           |> json_response(200) == %{"baseCurrency" => "EUR", "equityAiProvider" => "anthropic", "equityAiModel" => nil}

    # PATCH GBP + Gemini provider + model override
    assert build_conn()
           |> with_session_cookie(token)
           |> put_json_headers()
           |> patch("/api/preferences", %{
             "baseCurrency" => "GBP",
             "equityAiProvider" => "gemini",
             "equityAiModel" => "gemini-4-neon"
           })
           |> json_response(200) == %{
             "baseCurrency" => "GBP",
             "equityAiProvider" => "gemini",
             "equityAiModel" => "gemini-4-neon"
           }

    # Switch to Antigravity and clear model override back to server default
    assert build_conn()
           |> with_session_cookie(token)
           |> put_json_headers()
           |> patch("/api/preferences", %{"equityAiProvider" => "antigravity", "equityAiModel" => nil})
           |> json_response(200) == %{
             "baseCurrency" => "GBP",
             "equityAiProvider" => "antigravity",
             "equityAiModel" => nil
           }
  end
end
