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

    # Duplicate completed list 1 -> creates new open list with unpurchased items, cleared prices, no expenseId
    dup =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/shopping-lists/#{l1["id"]}/duplicate", %{})
      |> json_response(201)

    assert dup["id"] != l1["id"]
    assert dup["title"] == "Weekly run (copy)"
    assert dup["status"] == "open"
    assert dup["expenseId"] == nil
    assert dup["completedAt"] == nil
    assert dup["shoppingDate"] == today
    assert dup["store"]["id"] == s1["id"]
    assert dup["itemCount"] == 1
    assert dup["purchasedCount"] == 0
    assert dup["totalAmount"] == 0
    assert [dup_item] = dup["items"]
    assert dup_item["product"]["id"] == p1["id"]
    assert dup_item["quantity"] == 3
    assert dup_item["purchased"] == false
    assert dup_item["unitPrice"] == nil
    assert dup_item["totalPrice"] == nil

    # Duplicate with copyPrices: true & custom title preserves item prices
    dup_prices =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/shopping-lists/#{l1["id"]}/duplicate", %{"title" => "Next week", "copyPrices" => true})
      |> json_response(201)

    assert dup_prices["title"] == "Next week"
    assert [dup_p_item] = dup_prices["items"]
    assert dup_p_item["unitPrice"] == 4.5
    assert dup_p_item["purchased"] == false

    # Other user cannot duplicate list -> 404
    {other_user, _} = create_user_fixture()
    {other_token, _} = create_session_fixture(other_user)
    InvestorProfiles.assess(other_user.id, valid_assessment_payload())

    assert build_conn()
           |> with_session_cookie(other_token)
           |> put_json_headers()
           |> post("/api/shopping-lists/#{l1["id"]}/duplicate", %{})
           |> json_response(404)

    # Reopen list 1
    reopened = build_conn() |> with_session_cookie(token) |> post("/api/shopping-lists/#{l1["id"]}/reopen", %{}) |> json_response(200)
    assert reopened["status"] == "open"
    assert reopened["completedAt"] == nil

    # Delete list 1 with deleteExpense=true removes linked expense too
    assert build_conn() |> with_session_cookie(token) |> delete("/api/shopping-lists/#{l1["id"]}?deleteExpense=true") |> Map.get(:status) == 204
    assert build_conn() |> with_session_cookie(token) |> get("/api/expenses/#{exp_id}") |> json_response(404)
  end

  test "guest-accessible shared shopping list allows only purchased toggle and price updates, and revokes cleanly" do
    {user, _} = create_user_fixture()
    {auth_token, _} = create_session_fixture(user)
    InvestorProfiles.assess(user.id, valid_assessment_payload())

    today = Date.to_iso8601(Date.utc_today())

    store =
      build_conn()
      |> with_session_cookie(auth_token)
      |> put_json_headers()
      |> post("/api/stores", %{"name" => "Consum"})
      |> json_response(201)

    prod =
      build_conn()
      |> with_session_cookie(auth_token)
      |> put_json_headers()
      |> post("/api/products", %{"name" => "Whole Milk", "defaultUnit" => "unit"})
      |> json_response(201)

    list =
      build_conn()
      |> with_session_cookie(auth_token)
      |> put_json_headers()
      |> post("/api/shopping-lists", %{
        "storeId" => store["id"],
        "title" => "Weekend Run",
        "shoppingDate" => today,
        "currency" => "EUR",
        "category" => "groceries",
        "items" => [%{"productId" => prod["id"], "quantity" => 2, "purchased" => false}]
      })
      |> json_response(201)

    [item] = list["items"]

    # Owner enables sharing (idempotent)
    share1 =
      build_conn()
      |> with_session_cookie(auth_token)
      |> post("/api/shopping-lists/#{list["id"]}/share", %{})
      |> json_response(200)

    share2 =
      build_conn()
      |> with_session_cookie(auth_token)
      |> post("/api/shopping-lists/#{list["id"]}/share", %{})
      |> json_response(200)

    assert share1["shareToken"] == share2["shareToken"]
    assert String.ends_with?(share1["shareUrl"], "/shared/shopping/#{share1["shareToken"]}")
    share_token = share1["shareToken"]

    # Unauthenticated guest can view sanitized list (no userId or expenseId)
    shared =
      build_conn()
      |> get("/api/shared/shopping-lists/#{share_token}")
      |> json_response(200)

    assert shared["title"] == "Weekend Run"
    assert shared["store"]["name"] == "Consum"
    refute Map.has_key?(shared, "expenseId")
    refute Map.has_key?(shared, "userId")

    # Unauthenticated guest can mark item bought & update unitPrice (totalPrice auto-calculated)
    patched =
      build_conn()
      |> put_json_headers()
      |> patch("/api/shared/shopping-lists/#{share_token}/items/#{item["id"]}", %{
        "purchased" => true,
        "unitPrice" => 1.75
      })
      |> json_response(200)

    assert patched["purchased"] == true
    assert patched["unitPrice"] == 1.75
    assert patched["totalPrice"] == 3.5

    # Guest cannot alter disallowed fields (e.g. quantity or notes) -> 403
    forbidden =
      build_conn()
      |> put_json_headers()
      |> patch("/api/shared/shopping-lists/#{share_token}/items/#{item["id"]}", %{
        "quantity" => 99
      })
      |> json_response(403)

    assert forbidden["errorCode"] == "SHARED_ACTION_NOT_ALLOWED"

    # Once owner completes the list, guest edits are rejected with 409 while GET still works
    _ =
      build_conn()
      |> with_session_cookie(auth_token)
      |> post("/api/shopping-lists/#{list["id"]}/complete", %{})
      |> json_response(200)

    conflict =
      build_conn()
      |> put_json_headers()
      |> patch("/api/shared/shopping-lists/#{share_token}/items/#{item["id"]}", %{"purchased" => false})
      |> json_response(409)

    assert conflict["errorCode"] == "SHOPPING_LIST_COMPLETED"
    assert build_conn() |> get("/api/shared/shopping-lists/#{share_token}") |> json_response(200) |> Map.get("status") == "completed"

    # Owner revokes share link -> guest GET immediately returns 404
    assert build_conn() |> with_session_cookie(auth_token) |> delete("/api/shopping-lists/#{list["id"]}/share") |> Map.get(:status) == 204
    assert build_conn() |> get("/api/shared/shopping-lists/#{share_token}") |> json_response(404)

    # Well-known Universal Links & App Links endpoints return 200 JSON
    aasa = build_conn() |> get("/.well-known/apple-app-site-association") |> json_response(200)
    assert get_in(aasa, ["applinks", "details"]) |> is_list()
    assert build_conn() |> get("/.well-known/assetlinks.json") |> json_response(200) |> is_list()
  end
end
