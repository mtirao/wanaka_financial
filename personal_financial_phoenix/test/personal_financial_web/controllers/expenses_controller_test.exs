defmodule PersonalFinancialWeb.ExpensesControllerTest do
  use PersonalFinancialWeb.ConnCase, async: false

  alias PersonalFinancial.InvestorProfiles

  test "expenses CRUD, date filters, spentTime validation, PATCH clearing, and gate", %{conn: conn} do
    {user, _} = create_user_fixture()
    {token, _} = create_session_fixture(user)

    today = Date.utc_today()
    d1 = Date.to_iso8601(Date.add(today, -5))
    d2 = Date.to_iso8601(Date.add(today, -1))

    # Gated before investor profile
    resp_gated =
      conn
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/expenses", %{"date" => d1, "amount" => 20, "currency" => "USD", "category" => "dining"})

    assert json_response(resp_gated, 403)["errorCode"] == "INVESTOR_PROFILE_REQUIRED"

    {:ok, _} = InvestorProfiles.assess(user.id, valid_assessment_payload())

    # Invalid spentTime -> 422
    resp_bad_time =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/expenses", %{
        "date" => d1,
        "spentTime" => "25:99",
        "amount" => 15.5,
        "currency" => "USD",
        "category" => "dining"
      })

    assert json_response(resp_bad_time, 422)["errorDetails"]["fields"]["spentTime"] != nil

    # Create two expenses
    e1 =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/expenses", %{
        "date" => d1,
        "spentTime" => "19:30",
        "amount" => 42.75,
        "currency" => "USD",
        "category" => "dining",
        "description" => "Dinner"
      })
      |> json_response(201)

    assert e1["amount"] == 42.75
    assert e1["spentTime"] == "19:30"
    assert e1["shoppingListId"] == nil

    _e2 =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/expenses", %{
        "date" => d2,
        "amount" => 80,
        "currency" => "USD",
        "category" => "groceries"
      })
      |> json_response(201)

    # Filter with from/to
    filtered =
      build_conn()
      |> with_session_cookie(token)
      |> get("/api/expenses?from=#{d2}&to=#{d2}")
      |> json_response(200)

    assert length(filtered) == 1
    assert hd(filtered)["category"] == "groceries"

    # PATCH clears description and spentTime
    patched =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> patch("/api/expenses/#{e1["id"]}", %{"description" => nil, "spentTime" => nil, "amount" => 45})
      |> json_response(200)

    assert patched["description"] == nil
    assert patched["spentTime"] == nil
    assert patched["amount"] == 45

    # DELETE
    assert build_conn() |> with_session_cookie(token) |> delete("/api/expenses/#{e1["id"]}") |> Map.get(:status) == 204
  end
end
