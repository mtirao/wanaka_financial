defmodule PersonalFinancialWeb.ShoppingControllerTest do
  use PersonalFinancialWeb.ConnCase, async: false

  alias PersonalFinancial.InvestorProfiles
  alias PersonalFinancial.Shopping.Pricing

  test "Pricing resolves missing prices and normalizes weight units to kg" do
    {up, tp} = Pricing.resolve_item_prices(Decimal.new("2.5"), Decimal.new("4.00"), nil)
    assert Decimal.equal?(up, Decimal.new("4.0000"))
    assert Decimal.equal?(tp, Decimal.new("10.00"))

    {up2, tp2} = Pricing.resolve_item_prices(Decimal.new("4"), nil, Decimal.new("10.00"))
    assert Decimal.equal?(up2, Decimal.new("2.5000"))
    assert Decimal.equal?(tp2, Decimal.new("10.00"))

    assert {"kg", 10.0} == Pricing.normalize_unit_price("g", 0.01)
    assert {"unit", 3.5} == Pricing.normalize_unit_price("unit", 3.5)
  end

  test "full shopping workflow: stores, products, lists, items, complete/reopen expense sync, and price comparison", %{conn: conn} do
    {user, _} = create_user_fixture()
    {token, _} = create_session_fixture(user)
    {:ok, _} = InvestorProfiles.assess(user.id, valid_assessment_payload())

    today = Date.to_iso8601(Date.utc_today())

    # Create two stores
    s1 =
      conn
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/stores", %{"name" => "FreshMart", "address" => "Main St", "latitude" => 40.7, "longitude" => -74.0})
      |> json_response(201)

    s2 =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/stores", %{"name" => "BudgetGrocer"})
      |> json_response(201)

    # Create product + verify duplicate returns 409 PRODUCT_ALREADY_EXISTS
    p1 =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/products", %{"name" => "Milk", "brand" => "Organic", "presentation" => "1L", "defaultUnit" => "unit"})
      |> json_response(201)

    dup_resp =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/products", %{"name" => "milk", "brand" => "ORGANIC", "presentation" => "1l", "defaultUnit" => "unit"})

    assert json_response(dup_resp, 409)["errorCode"] == "PRODUCT_ALREADY_EXISTS"

    # Search products by ?q=
    searched = build_conn() |> with_session_cookie(token) |> get("/api/products?q=org") |> json_response(200)
    assert length(searched) == 1

    # Create shopping list 1 with initial item ($4.50/unit * 2 = $9.00)
    l1 =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/shopping-lists", %{
        "storeId" => s1["id"],
        "title" => "Weekly run",
        "shoppingDate" => today,
        "currency" => "USD",
        "items" => [
          %{"productId" => p1["id"], "quantity" => 2, "unitPrice" => 4.5, "purchased" => true}
        ]
      })
      |> json_response(201)

    assert l1["totalAmount"] == 9
    assert l1["itemCount"] == 1
    assert l1["purchasedCount"] == 1

    # Store/product in use cannot be deleted -> 409
    assert build_conn() |> with_session_cookie(token) |> delete("/api/stores/#{s1["id"]}") |> json_response(409)
           |> Map.get("errorCode") == "STORE_IN_USE"

    assert build_conn() |> with_session_cookie(token) |> delete("/api/products/#{p1["id"]}") |> json_response(409)
           |> Map.get("errorCode") == "PRODUCT_IN_USE"

    # Complete list 1 -> creates linked expense
    completed1 =
      build_conn()
      |> with_session_cookie(token)
      |> post("/api/shopping-lists/#{l1["id"]}/complete", %{})
      |> json_response(200)

    assert completed1["status"] == "completed"
    exp_id = completed1["expenseId"]
    assert is_binary(exp_id)

    # Linked expense appears with shoppingListId
    exp = build_conn() |> with_session_cookie(token) |> get("/api/expenses/#{exp_id}") |> json_response(200)
    assert exp["amount"] == 9
    assert exp["shoppingListId"] == l1["id"]
    assert exp["description"] == "FreshMart — Weekly run"

    # Editing item on completed list syncs linked expense amount
    item_id = hd(completed1["items"])["id"]

    build_conn()
    |> with_session_cookie(token)
    |> put_json_headers()
    |> patch("/api/shopping-lists/#{l1["id"]}/items/#{item_id}", %{"quantity" => 3})
    |> json_response(200)

    exp_synced = build_conn() |> with_session_cookie(token) |> get("/api/expenses/#{exp_id}") |> json_response(200)
    assert exp_synced["amount"] == 13.5

    # Create & complete list 2 at BudgetGrocer cheaper ($3.00/unit)
    l2 =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/shopping-lists", %{
        "storeId" => s2["id"],
        "shoppingDate" => today,
        "currency" => "USD",
        "items" => [%{"productId" => p1["id"], "quantity" => 1, "unitPrice" => 3.0, "purchased" => true}]
      })
      |> json_response(201)

    build_conn() |> with_session_cookie(token) |> post("/api/shopping-lists/#{l2["id"]}/complete", %{}) |> json_response(200)

    # Price comparison picks BudgetGrocer as cheapestStoreId
    prices = build_conn() |> with_session_cookie(token) |> get("/api/products/#{p1["id"]}/prices?currency=USD") |> json_response(200)
    assert prices["cheapestStoreId"] == s2["id"]
    assert length(prices["stores"]) == 2
    assert hd(prices["stores"])["latestNormalizedPrice"] == 3.0

    # Reopen list 1
    reopened = build_conn() |> with_session_cookie(token) |> post("/api/shopping-lists/#{l1["id"]}/reopen", %{}) |> json_response(200)
    assert reopened["status"] == "open"
    assert reopened["completedAt"] == nil

    # Delete list 1 with deleteExpense=true removes linked expense too
    assert build_conn() |> with_session_cookie(token) |> delete("/api/shopping-lists/#{l1["id"]}?deleteExpense=true") |> Map.get(:status) == 204
    assert build_conn() |> with_session_cookie(token) |> get("/api/expenses/#{exp_id}") |> json_response(404)
  end
end
