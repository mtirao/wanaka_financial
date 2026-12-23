defmodule PersonalFinancialWeb.Phase5LiveTest do
  use PersonalFinancialWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias PersonalFinancial.{Accounts, Expenses, InvestorProfiles, Shopping}

  defp sign_in_conn(conn, user) do
    {token, _session} = create_session_fixture(user)
    with_session_cookie(conn, token)
  end

  defp assess_user!(user) do
    {:ok, _} = InvestorProfiles.assess(user.id, valid_assessment_payload())
    :ok
  end

  describe "Route guards for Phase 5 routes" do
    test "unauthenticated Phase 5 routes redirect to /login", %{conn: conn} do
      for path <- ["/shopping", "/nudges", "/investor-profile", "/profile"] do
        assert {:error, {:redirect, %{to: "/login"}}} = live(conn, path)
      end
    end
  end

  describe "ShoppingLive & ShoppingDetailLive" do
    test "creates stores, products, shopping list, items, completes trip into Expense, and compares prices", %{conn: conn} do
      {user, _pw} = create_user_fixture()
      assess_user!(user)
      authed = sign_in_conn(conn, user)

      {:ok, view, html} = live(authed, "/shopping")
      assert html =~ "Shopping"

      # Add store
      view |> element("button[phx-value-tab='stores']", "Go to Stores") |> render_click()
      view |> element("button", "+ Add store") |> render_click()

      view
      |> form("form[phx-submit='save_store']", %{"name" => "Trader Joe's", "address" => "100 Main St"})
      |> render_submit()

      assert render(view) =~ "Trader Joe&#39;s"

      # Add product
      view |> element("button[phx-value-tab='products']") |> render_click()
      view |> element("button", "+ Add product") |> render_click()

      view
      |> form("form[phx-submit='save_product']", %{
        "name" => "Organic Milk",
        "brand" => "TJ",
        "default_unit" => "unit"
      })
      |> render_submit()

      assert render(view) =~ "Organic Milk"

      # Create list -> redirects to /shopping/:id
      [store] = Shopping.list_stores(user.id)
      [prod] = Shopping.list_products(user.id)

      view |> element("button[phx-value-tab='lists']") |> render_click()
      view |> element("button", "+ New list") |> render_click()

      {:error, {:live_redirect, %{to: list_path}}} =
        view
        |> form("form[phx-submit='save_list']", %{
          "store_id" => store.id,
          "title" => "Weekly run",
          "shopping_date" => Date.to_iso8601(Date.utc_today()),
          "currency" => "USD",
          "category" => "groceries"
        })
        |> render_submit()

      assert String.starts_with?(list_path, "/shopping/")

      # Mount ShoppingDetailLive, add purchased item, complete trip
      {:ok, detail_view, detail_html} = live(authed, list_path)
      assert detail_html =~ "Weekly run"

      detail_view |> element("button", "+ Add item") |> render_click()

      detail_view
      |> form("form[phx-submit='save_item']", %{
        "product_id" => prod.id,
        "quantity" => "2",
        "unit" => "unit",
        "unit_price" => "4.50",
        "purchased" => "true"
      })
      |> render_submit()

      after_item = render(detail_view)
      assert after_item =~ "Organic Milk"
      assert after_item =~ "$9.00"

      completed_html = detail_view |> element("button", "Complete trip") |> render_click()
      assert completed_html =~ "Completed"
      assert completed_html =~ "Synced to Expenses"

      # Verify linked expense was created
      assert [%{description: desc}] = Expenses.list_expenses(user.id)
      assert desc =~ "Trader Joe's"

      # Duplicate completed list from ShoppingDetailLive -> redirects to new open copy with unpurchased item
      {:error, {:live_redirect, %{to: dup_path}}} =
        detail_view |> element("button[phx-click='duplicate_list']") |> render_click()

      assert String.starts_with?(dup_path, "/shopping/")
      assert dup_path != list_path

      {:ok, dup_view, dup_html} = live(authed, dup_path)
      assert dup_html =~ "Weekly run (copy)"
      assert dup_html =~ "Open"
      assert dup_html =~ "Organic Milk"

      # Owner shares the open duplicated list -> public unauthenticated guest LiveView works
      share_html = dup_view |> element("button[phx-click='open_share']") |> render_click()
      assert share_html =~ "Share shopping list"
      [_, share_token] = Regex.run(~r|/shared/shopping/([A-Za-z0-9_-]+)|, share_html)

      {:ok, guest_view, guest_html} = live(build_conn(), "/shared/shopping/#{share_token}")
      assert guest_html =~ "Weekly run (copy)"
      assert guest_html =~ "Organic Milk"
      assert guest_html =~ "wanaka://shared/shopping/#{share_token}"
      refute guest_html =~ "+ Add item"
      refute guest_html =~ "Delete"

      # Guest marks item bought and updates price
      [dup_list] = Shopping.list_shopping_lists(user.id) |> Enum.filter(&(&1.title == "Weekly run (copy)"))
      {:ok, dup_detail} = Shopping.get_shopping_list(user.id, dup_list.id)
      [dup_item] = dup_detail.items

      guest_view |> element("button[phx-click='open_price_modal'][phx-value-id='#{dup_item.id}']") |> render_click()

      after_price =
        guest_view
        |> form("form[phx-submit='save_price']", %{"unit_price" => "5.25", "purchased" => "true"})
        |> render_submit()

      assert after_price =~ "$10.50"
      assert after_price =~ "1 of 1 items bought"

      # Owner revokes sharing -> guest link is no longer valid
      dup_view |> element("button[phx-click='revoke_share']") |> render_click()
      {:ok, _revoked_view, revoked_html} = live(build_conn(), "/shared/shopping/#{share_token}")
      assert revoked_html =~ "Link unavailable"

      # Duplicate directly from ShoppingLive list card too
      {:ok, shop_lists_view, _} = live(authed, "/shopping")

      {:error, {:live_redirect, %{to: dup_path2}}} =
        shop_lists_view |> element("button[phx-click='duplicate_list'][phx-value-id='#{hd(Shopping.list_shopping_lists(user.id)).id}']") |> render_click()

      assert String.starts_with?(dup_path2, "/shopping/")

      # Back on /shopping products tab -> compare prices shows Trader Joe's as Cheapest
      {:ok, shop_view2, _} = live(authed, "/shopping?tab=products")
      cmp_html = shop_view2 |> element("button[phx-click='compare_prices'][phx-value-id='#{prod.id}']") |> render_click()
      assert cmp_html =~ "Cheapest"
      assert cmp_html =~ "$4.50 / unit"
    end
  end

  describe "NudgesLive" do
    test "creates North Star goal, analyzes expenses, and resolves nudge to credit rescued cash", %{conn: conn} do
      {user, _pw} = create_user_fixture()
      today = Date.utc_today()

      # Seed 5 dining expenses (ungated test data) so analyzer finds a cluster
      for i <- 0..4 do
        {:ok, _} =
          Expenses.create_expense(user.id, %{
            "date" => Date.to_iso8601(Date.add(today, -i * 7)),
            "spentTime" => "20:15",
            "amount" => 40.0,
            "currency" => "USD",
            "category" => "dining",
            "description" => "Friday dinner"
          })
      end

      {:ok, view, html} = live(sign_in_conn(conn, user), "/nudges")
      assert html =~ "Behavioral Nudges"

      # Create goal
      view |> element("button", "+ Set North Star goal") |> render_click()

      view
      |> form("form[phx-submit='save_goal']", %{
        "goal_name" => "Kyoto Trip",
        "target_amount" => "2000",
        "current_amount" => "100",
        "currency" => "USD",
        "notifications_enabled" => "true"
      })
      |> render_submit()

      assert render(view) =~ "Kyoto Trip"

      # Run analysis
      analyzed = view |> element("button", "Analyze spending") |> render_click()
      assert analyzed =~ "I avoided it"

      # Resolve as avoided -> credits rescued cash
      resolved = view |> element("button[phx-value-outcome='avoided']") |> render_click()
      assert resolved =~ "Avoided"
      assert resolved =~ "$40.00"
    end
  end

  describe "InvestorProfileLive" do
    test "shows empty state before assessment, submits risk assessment, and renders full profile cards", %{conn: conn} do
      {user, _pw} = create_user_fixture()

      # Visiting without ?assess=1 shows the discovery empty state
      {:ok, _empty_view, empty_html} = live(sign_in_conn(conn, user), "/investor-profile")
      assert empty_html =~ "Discover your investor profile"
      assert empty_html =~ "Take the assessment"

      {:ok, view, html} = live(sign_in_conn(conn, user), "/investor-profile?assess=1")
      assert html =~ "Investor Risk Assessment"
      assert html =~ "Your finances"
      assert html =~ "Your attitude to risk"

      view
      |> form("form[phx-submit='submit_assessment']", %{
        "time_horizon_years" => "20",
        "emergency_fund_months" => "6",
        "investable_amount" => "30000",
        "monthly_contribution" => "1000",
        "currency" => "USD",
        "experience_level" => "intermediate",
        "max_acceptable_loss_pct" => "25",
        "market_drop_reaction" => "buy_more"
      })
      |> render_submit()

      saved = render(view)
      assert saved =~ "Your risk profile"
      assert saved =~ "How it was scored"
      assert saved =~ "Financial capacity"
      assert saved =~ "Risk tolerance"
      assert saved =~ "Target allocation"
      assert saved =~ "Your answers"
      assert saved =~ "20 years"
      assert saved =~ "6 months"
      assert saved =~ "Buy more"
      assert saved =~ "Retake assessment"
      refute saved =~ "Complete your investor profile before adding"
    end
  end

  describe "ProfileLive" do
    test "saves profile, updates currency, and completes 2-step account deletion", %{conn: conn} do
      {user, pw} = create_user_fixture()
      authed = sign_in_conn(conn, user)

      {:ok, view, html} = live(authed, "/profile")
      assert html =~ user.username

      view
      |> form("form[phx-submit='save_profile']", %{
        "firstname" => "Ada",
        "lastname" => "Lovelace",
        "email" => "ada@wanaka.test",
        "cellphone" => "+1 555-0100",
        "phone" => "",
        "gender" => "Female",
        "address" => "10 Downing",
        "city" => "London"
      })
      |> render_submit()

      assert render(view) =~ "Ada Lovelace"

      # Update base currency
      view
      |> form("#profile-currency-form", %{"base_currency" => "EUR"})
      |> render_change()

      assert PersonalFinancial.Preferences.get_preferences(user.id).baseCurrency == "EUR"

      # Two-step delete
      view
      |> form("form[phx-submit='request_delete_token']", %{"password" => pw})
      |> render_submit()

      assert render(view) =~ "Permanently delete account"

      assert {:error, {:redirect, %{to: "/"}}} =
               view |> element("button[phx-click='confirm_delete_account']") |> render_click()

      assert is_nil(Accounts.find_user_by_username(user.username))
    end
  end

  describe "Phoenix PubSub real-time updates from /api/* mutations" do
    test "POST /api/assets live-updates an open OverviewLive dashboard without page refresh", %{conn: conn} do
      {user, _pw} = create_user_fixture()
      assess_user!(user)
      {token, _} = create_session_fixture(user)

      # Open OverviewLive in a simulated browser session
      {:ok, view, initial_html} = live(with_session_cookie(conn, token), "/overview")
      assert initial_html =~ "$0.00"

      # Simulate an iOS / Android client posting a new asset via JSON API
      api_conn =
        build_conn()
        |> with_session_cookie(token)
        |> put_json_headers()
        |> post("/api/assets", %{
          "kind" => "asset",
          "name" => "iOS Savings Account",
          "category" => "bank_account",
          "currency" => "USD",
          "value" => 12_345.67,
          "valuedAt" => Date.to_iso8601(Date.utc_today())
        })

      assert api_conn.status == 201

      # LiveView receives {:user_event, :holdings_changed} and re-renders automatically!
      updated_html = render(view)
      assert updated_html =~ "$12,345.67"
    end

    test "POST /api/expenses live-updates an open ExpensesLive page without page refresh", %{conn: conn} do
      {user, _pw} = create_user_fixture()
      assess_user!(user)
      {token, _} = create_session_fixture(user)

      {:ok, view, initial_html} = live(with_session_cookie(conn, token), "/expenses")
      assert initial_html =~ "No expenses recorded"

      api_conn =
        build_conn()
        |> with_session_cookie(token)
        |> put_json_headers()
        |> post("/api/expenses", %{
          "date" => Date.to_iso8601(Date.utc_today()),
          "amount" => 88.50,
          "currency" => "USD",
          "category" => "groceries",
          "description" => "Android Synced Groceries"
        })

      assert api_conn.status == 201

      updated_html = render(view)
      assert updated_html =~ "Android Synced Groceries"
      assert updated_html =~ "$88.50"
    end
  end
end
