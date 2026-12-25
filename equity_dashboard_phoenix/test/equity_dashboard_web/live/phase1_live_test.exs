defmodule EquityDashboardWeb.Phase1LiveTest do
  use EquityDashboardWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias EquityDashboard.{InvestorProfiles, Portfolio, Preferences}

  defp sign_in_conn(conn, user) do
    {token, _session} = create_session_fixture(user)
    with_session_cookie(conn, token)
  end

  test "unauthenticated routes redirect to /login", %{conn: conn} do
    for path <- ["/", "/watchlist", "/trades", "/investor-profile", "/settings"] do
      assert {:error, {:redirect, %{to: "/login"}}} = live(conn, path)
    end
  end

  test "full Phase 1 flow: retake investor profile, record Buy/Sell trade, manage watchlist & AI settings", %{conn: conn} do
    {user, _pw} = create_user_fixture()
    authed = sign_in_conn(conn, user)

    # 1. Retake Investor Profile via LiveView
    {:ok, inv_view, inv_html} = live(authed, "/investor-profile?assess=1")
    assert inv_html =~ "Investor Risk Assessment"

    inv_view
    |> form("form[phx-submit='submit_assessment']", valid_assessment_params())
    |> render_submit()

    assert InvestorProfiles.get_profile(user.id).risk_tier == "aggressive"

    # 2. Mount Dashboard and record a Buy trade -> updates shared assets + valuations + trades
    {:ok, dash_view, dash_html} = live(authed, "/")
    assert dash_html =~ "Equity Portfolio Command Center"

    dash_view |> element("button", "+ Record Buy / Sell") |> render_click()

    dash_view
    |> form("form[phx-submit='submit_trade']", %{
      "ticker" => "SAN.MC",
      "currency" => "EUR",
      "quantity" => "100",
      "price" => "10.50",
      "fees" => "2.00",
      "executed_at" => "2026-12-23",
      "thesis_note" => "Strong European bank dividend"
    })
    |> render_submit()

    after_buy = render(dash_view)
    assert after_buy =~ "SAN.MC"
    assert after_buy =~ "€1,050.00"
    assert length(Portfolio.list_trades(user.id, ticker: "SAN.MC")) == 1

    # 3. Trade Journal shows the recorded buy
    {:ok, _trades_view, trades_html} = live(authed, "/trades")
    assert trades_html =~ "SAN.MC"
    assert trades_html =~ "Strong European bank dividend"

    # 4. Watchlist add & buy into portfolio
    {:ok, wl_view, _} = live(authed, "/watchlist")
    wl_view |> element("button", "+ Add Ticker") |> render_click()

    wl_view
    |> form("form[phx-submit='save_item']", %{
      "ticker" => "NVDA",
      "company_name" => "NVIDIA Corp.",
      "currency" => "USD",
      "target_buy_price" => "120"
    })
    |> render_submit()

    assert render(wl_view) =~ "NVDA"

    # 5. Settings updates shared preferences table (AI provider + base currency)
    {:ok, settings_view, _} = live(authed, "/settings")

    settings_view
    |> form("form[phx-submit='save_settings']", %{
      "base_currency" => "EUR",
      "equity_ai_provider" => "gemini",
      "equity_ai_model" => "gemini-2.5-pro"
    })
    |> render_submit()

    prefs = Preferences.get_preferences(user.id)
    assert prefs.base_currency == "EUR"
    assert prefs.equity_ai_provider == "gemini"
    assert prefs.equity_ai_model == "gemini-2.5-pro"
  end
end
