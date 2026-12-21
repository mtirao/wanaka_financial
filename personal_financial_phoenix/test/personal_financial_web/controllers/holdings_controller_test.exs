defmodule PersonalFinancialWeb.HoldingsControllerTest do
  use PersonalFinancialWeb.ConnCase, async: false

  alias PersonalFinancial.InvestorProfiles

  test "investor profile gate blocks writes until assessed, while reads stay ungated", %{conn: conn} do
    {user, _} = create_user_fixture()
    {token, _} = create_session_fixture(user)

    # GET works without investor profile
    assert conn |> with_session_cookie(token) |> get("/api/assets") |> json_response(200) == []

    # POST blocked with 403 INVESTOR_PROFILE_REQUIRED
    resp =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/assets", %{
        "kind" => "asset",
        "name" => "Checking",
        "category" => "bank_account",
        "currency" => "USD",
        "value" => 1000,
        "valuedAt" => Date.to_iso8601(Date.utc_today())
      })

    assert json_response(resp, 403)["errorCode"] == "INVESTOR_PROFILE_REQUIRED"
  end

  test "full asset, equity quantity, valuations, LAST_VALUATION 409, and owner isolation", %{conn: conn} do
    {user, _} = create_user_fixture()
    {other_user, _} = create_user_fixture()
    {token, _} = create_session_fixture(user)
    {other_token, _} = create_session_fixture(other_user)
    {:ok, _} = InvestorProfiles.assess(user.id, valid_assessment_payload())

    today = Date.to_iso8601(Date.utc_today())
    yesterday = Date.to_iso8601(Date.add(Date.utc_today(), -1))

    # Quantity on non-equity -> 422
    resp_bad_qty =
      conn
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/assets", %{
        "kind" => "asset",
        "name" => "Cash",
        "category" => "cash",
        "currency" => "USD",
        "quantity" => 5,
        "value" => 100,
        "valuedAt" => today
      })

    assert json_response(resp_bad_qty, 422)["errorDetails"]["fields"]["quantity"] != nil

    # Create equity asset with quantity
    resp_create =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/assets", %{
        "kind" => "asset",
        "name" => "AAPL",
        "category" => "equity",
        "currency" => "USD",
        "notes" => "Long term",
        "quantity" => 12.5,
        "value" => 200.25,
        "valuedAt" => yesterday
      })

    asset = json_response(resp_create, 201)
    assert asset["name"] == "AAPL"
    assert asset["quantity"] == 12.5
    assert asset["currentValue"] == 200.25
    assert asset["previousValue"] == nil
    aid = asset["id"]

    # Other user gets 404
    assert build_conn() |> with_session_cookie(other_token) |> get("/api/assets/#{aid}") |> json_response(404)
           |> Map.get("errorCode") == "ASSET_NOT_FOUND"

    # List valuations returns initial valuation
    [v1] = build_conn() |> with_session_cookie(token) |> get("/api/assets/#{aid}/valuations") |> json_response(200)

    # Deleting only valuation -> 409 LAST_VALUATION
    resp_last =
      build_conn()
      |> with_session_cookie(token)
      |> delete("/api/assets/#{aid}/valuations/#{v1["id"]}")

    assert json_response(resp_last, 409)["errorCode"] == "LAST_VALUATION"

    # Add second valuation today (and a third valuation same day)
    v2 =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/assets/#{aid}/valuations", %{"value" => 210, "valuedAt" => today, "note" => "morning"})
      |> json_response(201)

    Process.sleep(5)

    v3 =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/assets/#{aid}/valuations", %{"value" => 215.5, "valuedAt" => today, "note" => "close"})
      |> json_response(201)

    # Asset currentValue reflects latest (valuedAt, createdAt) and previousValue is v2
    refetched = build_conn() |> with_session_cookie(token) |> get("/api/assets/#{aid}") |> json_response(200)
    assert refetched["currentValue"] == 215.5
    assert refetched["previousValue"] == 210

    # GET /api/valuations returns all 3
    all_vals = build_conn() |> with_session_cookie(token) |> get("/api/valuations") |> json_response(200)
    assert length(all_vals) == 3

    # PATCH valuation note to null clears it
    patched_val =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> patch("/api/assets/#{aid}/valuations/#{v3["id"]}", %{"note" => nil, "value" => 216})
      |> json_response(200)

    assert patched_val["note"] == nil
    assert patched_val["value"] == 216

    # DELETE non-last valuation succeeds (204)
    assert build_conn()
           |> with_session_cookie(token)
           |> delete("/api/assets/#{aid}/valuations/#{v2["id"]}")
           |> Map.get(:status) == 204

    # PATCH asset switching away from equity clears quantity, and notes: null clears notes
    patched_asset =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> patch("/api/assets/#{aid}", %{"category" => "other", "notes" => nil})
      |> json_response(200)

    assert patched_asset["category"] == "other"
    assert patched_asset["notes"] == nil
    assert patched_asset["quantity"] == nil

    # DELETE asset succeeds (204)
    assert build_conn() |> with_session_cookie(token) |> delete("/api/assets/#{aid}") |> Map.get(:status) == 204
  end
end
