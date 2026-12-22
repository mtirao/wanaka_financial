defmodule PersonalFinancialWeb.CoreLiveTest do
  use PersonalFinancialWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias PersonalFinancial.{Accounts, InvestorProfiles}

  defp sign_in_conn(conn, user) do
    {token, _session} = create_session_fixture(user)
    with_session_cookie(conn, token)
  end

  defp assess_user!(user) do
    {:ok, _} = InvestorProfiles.assess(user.id, valid_assessment_payload())
    :ok
  end

  describe "HomeLive & AuthLive & BrowserAuthController" do
    test "GET / renders full landing page for guests and shows dashboard CTA for signed-in users", %{conn: conn} do
      {:ok, _view, html} = live(conn, "/")
      assert html =~ "Wanaka Personal Financial"
      assert html =~ "See your entire financial picture"
      assert html =~ "Net Worth Overview"
      assert html =~ "$142,860.40"
      assert html =~ "Everything you need to understand and grow your finances"
      assert html =~ "A simple rhythm that keeps you on track"
      assert html =~ "Your financial life belongs only to you"
      assert html =~ "One account across every screen"
      assert html =~ "Ready to check in on your finances?"
      assert html =~ "Sign in"
      assert html =~ "/privacy"
      assert html =~ "/terms"

      {user, _pw} = create_user_fixture()
      {:ok, _view, auth_html} = live(sign_in_conn(conn, user), "/")
      assert auth_html =~ "Go to Dashboard"
      assert auth_html =~ "Open your dashboard"
      assert auth_html =~ "/privacy"
      assert auth_html =~ "/terms"
    end

    test "GET /privacy and /terms render legal documents for both guests and signed-in users", %{conn: conn} do
      {:ok, _view, priv_html} = live(conn, "/privacy")
      assert priv_html =~ "Privacy Policy"
      assert priv_html =~ "support@wanaka.com.ar"
      assert priv_html =~ "Back to home"

      {:ok, _view, terms_html} = live(conn, "/terms")
      assert terms_html =~ "Terms of Service"
      assert terms_html =~ "Not financial, investment, legal, or tax advice"

      {user, _pw} = create_user_fixture()
      {:ok, _view, authed_priv} = live(sign_in_conn(conn, user), "/privacy")
      assert authed_priv =~ "Privacy Policy"
      assert authed_priv =~ "Back to profile"
    end

    test "unauthenticated protected LiveViews redirect to /login", %{conn: conn} do
      for path <- ["/overview", "/assets", "/debts", "/expenses"] do
        assert {:error, {:redirect, %{to: "/login"}}} = live(conn, path)
      end
    end

    test "POST /session/login sets wanaka_session cookie and POST /session/logout clears it", %{conn: conn} do
      {user, pw} = create_user_fixture()

      {:ok, _view, login_html} = live(conn, "/login")
      assert login_html =~ "Sign in"

      # Wrong password
      bad_conn = post(conn, "/session/login", %{"username" => user.username, "password" => "wrongpass"})
      assert redirected_to(bad_conn) == "/login"
      assert Phoenix.Flash.get(bad_conn.assigns.flash, :error) =~ "Incorrect"

      # Valid login
      ok_conn = post(conn, "/session/login", %{"username" => user.username, "password" => pw, "remember_me" => "true"})
      assert redirected_to(ok_conn) == "/overview"
      assert cookie = ok_conn.resp_cookies[Accounts.cookie_name()]
      assert is_binary(cookie.value) and byte_size(cookie.value) > 10

      # Authenticated user visiting /login is redirected to /overview
      authed_conn = with_session_cookie(build_conn(), cookie.value)
      assert {:error, {:live_redirect, %{to: "/overview"}}} = live(authed_conn, "/login")

      # Logout clears session
      out_conn = post(authed_conn, "/session/logout")
      assert redirected_to(out_conn) == "/"
      assert out_conn.resp_cookies[Accounts.cookie_name()].max_age == 0
    end
  end

  describe "OverviewLive" do
    test "displays net worth, switches time ranges, and updates base currency", %{conn: conn} do
      {user, _pw} = create_user_fixture()
      assess_user!(user)

      {:ok, view, html} = live(sign_in_conn(conn, user), "/overview")
      assert html =~ "Net worth"
      assert html =~ "USD"

      html_3m = view |> element("button[phx-value-range='3m']") |> render_click()
      assert html_3m =~ "3M"

      html_eur =
        view
        |> form("form[phx-change='change_currency']", %{"base_currency" => "EUR"})
        |> render_change()

      assert html_eur =~ "Net worth summary in EUR"
      assert html_eur =~ "€"
    end
  end

  describe "HoldingsLive & AssetDetailLive" do
    test "enforces investor profile gate before allowing holding creation", %{conn: conn} do
      {user, _pw} = create_user_fixture()
      {:ok, view, html} = live(sign_in_conn(conn, user), "/assets")
      assert html =~ "Complete your investor profile"

      gated_html = view |> element("button", "+ Add Asset") |> render_click()
      assert gated_html =~ "Investor profile required"
    end

    test "creates an equity asset, records/edits/deletes valuations, enforces LAST_VALUATION, and deletes holding", %{conn: conn} do
      {user, _pw} = create_user_fixture()
      assess_user!(user)
      authed = sign_in_conn(conn, user)

      {:ok, view, _html} = live(authed, "/assets")
      view |> element("button", "+ Add Asset") |> render_click()

      # Switch category to equity so shares input renders
      view |> element("select#holding_category") |> render_change(%{"category" => "equity"})

      view
      |> form("form[phx-submit='save_holding']", %{
        "name" => "Vanguard S&P 500",
        "category" => "equity",
        "currency" => "USD",
        "value" => "10000",
        "valued_at" => "2026-01-10",
        "quantity" => "20"
      })
      |> render_submit()

      rendered = render(view)
      assert rendered =~ "Vanguard S&amp;P 500"
      assert rendered =~ "$10,000.00"
      assert rendered =~ "20 shares"

      # Navigate into AssetDetailLive
      [asset] = PersonalFinancial.Holdings.list_assets(user.id, "asset")
      {:ok, detail_view, detail_html} = live(authed, "/assets/#{asset.id}")
      assert detail_html =~ "Vanguard S&amp;P 500"
      assert detail_html =~ "Valuation history (1)"

      # Deleting the sole valuation is rejected by LAST_VALUATION
      {:ok, [first_val]} = PersonalFinancial.Holdings.list_valuations(user.id, asset.id)
      err_html = detail_view |> element("button[phx-click='delete_val'][phx-value-id='#{first_val.id}']") |> render_click()
      assert err_html =~ "at least one value"

      # Record a second valuation -> SVG chart renders
      detail_view |> element("button", "+ Record valuation") |> render_click()

      detail_view
      |> form("form[phx-submit='save_add_val']", %{
        "value" => "11250",
        "valued_at" => "2026-02-10",
        "note" => "Q1 update"
      })
      |> render_submit()

      updated_html = render(detail_view)
      assert updated_html =~ "Valuation history (2)"
      assert updated_html =~ "$11,250.00"
      assert updated_html =~ "<svg"

      # Now deleting the first valuation succeeds
      after_del = detail_view |> element("button[phx-click='delete_val'][phx-value-id='#{first_val.id}']") |> render_click()
      assert after_del =~ "Valuation history (1)"

      # Edit holding name
      detail_view |> element("button[phx-click='open_edit_holding']") |> render_click()

      detail_view
      |> form("form[phx-submit='save_edit_holding']", %{
        "name" => "Vanguard VOO",
        "category" => "equity",
        "quantity" => "22",
        "notes" => "Core ETF"
      })
      |> render_submit()

      assert render(detail_view) =~ "Vanguard VOO"

      # Delete holding redirects back to /assets
      assert {:error, {:live_redirect, %{to: "/assets"}}} =
               detail_view |> element("button[phx-click='delete_holding']") |> render_click()
    end

    test "debts page creates and displays liabilities", %{conn: conn} do
      {user, _pw} = create_user_fixture()
      assess_user!(user)

      {:ok, view, html} = live(sign_in_conn(conn, user), "/debts")
      assert html =~ "Debts"

      view |> element("button", "+ Add Debt") |> render_click()

      view
      |> form("form[phx-submit='save_holding']", %{
        "name" => "Home Mortgage",
        "category" => "mortgage",
        "currency" => "USD",
        "value" => "250000",
        "valued_at" => "2026-01-01"
      })
      |> render_submit()

      rendered = render(view)
      assert rendered =~ "Home Mortgage"
      assert rendered =~ "$250,000.00"
    end
  end

  describe "ExpensesLive" do
    test "records, edits, navigates months, and deletes expenses", %{conn: conn} do
      {user, _pw} = create_user_fixture()
      assess_user!(user)
      today = Date.utc_today()
      today_iso = Date.to_iso8601(today)

      {:ok, view, html} = live(sign_in_conn(conn, user), "/expenses")
      assert html =~ "Expenses"
      assert html =~ "<svg"

      view |> element("button", "+ Add expense") |> render_click()
      view |> element("button[phx-click='pick_category'][phx-value-category='dining']") |> render_click()

      view
      |> form("form[phx-submit='save_expense']", %{
        "amount" => "42.50",
        "currency" => "USD",
        "date" => today_iso,
        "spent_time" => "19:30",
        "description" => "Tacos"
      })
      |> render_submit()

      after_add = render(view)
      assert after_add =~ "Tacos"
      assert after_add =~ "$42.50"
      assert after_add =~ "Eating out"

      # Edit expense
      [exp] = PersonalFinancial.Expenses.list_expenses(user.id)
      view |> element("button[phx-click='open_edit'][phx-value-id='#{exp.id}']") |> render_click()

      view
      |> form("form[phx-submit='save_expense']", %{
        "amount" => "55.00",
        "currency" => "USD",
        "date" => today_iso,
        "description" => "Tacos & drinks"
      })
      |> render_submit()

      after_edit = render(view)
      assert after_edit =~ "Tacos &amp; drinks"
      assert after_edit =~ "$55.00"

      # Navigate to previous month via patch
      prev_html = view |> element("a[aria-label='Previous month']") |> render_click()
      assert prev_html =~ "No expenses recorded"

      # Go back to current month and delete
      view |> element("a[aria-label='Next month']") |> render_click()
      after_del = view |> element("button[phx-click='delete_expense'][phx-value-id='#{exp.id}']") |> render_click()
      assert after_del =~ "No expenses recorded"
    end
  end
end
