defmodule PersonalFinancialWeb.FxAndNetWorthControllerTest do
  use PersonalFinancialWeb.ConnCase, async: false

  alias PersonalFinancial.InvestorProfiles

  test "GET /api/fx/rates returns re-based rates and empty map for unknown base", %{conn: conn} do
    {user, _} = create_user_fixture()
    {token, _} = create_session_fixture(user)

    usd = conn |> with_session_cookie(token) |> get("/api/fx/rates") |> json_response(200)
    assert usd["base"] == "USD"
    assert usd["rates"]["USD"] == 1.0
    assert is_number(usd["rates"]["EUR"])

    eur = build_conn() |> with_session_cookie(token) |> get("/api/fx/rates?base=EUR") |> json_response(200)
    assert eur["base"] == "EUR"
    assert eur["rates"]["EUR"] == 1.0

    unknown = build_conn() |> with_session_cookie(token) |> get("/api/fx/rates?base=ZZZ") |> json_response(200)
    assert unknown["rates"] == %{}
  end

  test "GET /api/net-worth and GET /api/account/export reflect assets, liabilities, and expenses", %{conn: conn} do
    {user, _} = create_user_fixture()
    {token, _} = create_session_fixture(user)
    {:ok, _} = InvestorProfiles.assess(user.id, valid_assessment_payload())

    today = Date.to_iso8601(Date.utc_today())

    # Add asset ($1000), liability ($250), and expense ($50)
    build_conn()
    |> with_session_cookie(token)
    |> put_json_headers()
    |> post("/api/assets", %{
      "kind" => "asset",
      "name" => "Savings",
      "category" => "bank_account",
      "currency" => "USD",
      "value" => 1000,
      "valuedAt" => today
    })
    |> json_response(201)

    build_conn()
    |> with_session_cookie(token)
    |> put_json_headers()
    |> post("/api/assets", %{
      "kind" => "liability",
      "name" => "Card",
      "category" => "credit_card",
      "currency" => "USD",
      "value" => 250,
      "valuedAt" => today
    })
    |> json_response(201)

    build_conn()
    |> with_session_cookie(token)
    |> put_json_headers()
    |> post("/api/expenses", %{
      "date" => today,
      "amount" => 50,
      "currency" => "USD",
      "category" => "groceries"
    })
    |> json_response(201)

    nw = conn |> with_session_cookie(token) |> get("/api/net-worth?currency=USD") |> json_response(200)
    assert nw["currency"] == "USD"
    assert nw["totalAssets"] == 1000.0
    assert nw["totalLiabilities"] == 250.0
    assert nw["totalExpenses"] == 50.0
    assert nw["netWorth"] == 700.0
    assert nw["assetCount"] == 1
    assert nw["liabilityCount"] == 1
    assert nw["expenseCount"] == 1
    assert length(nw["history"]) == 1

    export = build_conn() |> with_session_cookie(token) |> get("/api/account/export") |> json_response(200)
    assert length(export["assets"]) == 2
    assert length(export["valuations"]) == 2
    assert length(export["expenses"]) == 1
  end
end
