defmodule EquityDashboardWeb.Phase5WorkbenchTest do
  use EquityDashboardWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias EquityDashboard.{Fixtures, Portfolio, Research, Watchlist}
  alias EquityDashboard.MarketData.Technicals

  defp authenticated_conn(conn) do
    {user, _pw} = Fixtures.create_user_fixture()
    Fixtures.assess_user!(user)
    {token, _session} = Fixtures.create_session_fixture(user)
    {user, Fixtures.with_session_cookie(conn, token)}
  end

  test "Dashboard ticker search navigates directly to /equities/:ticker workbench", %{conn: conn} do
    {_user, conn} = authenticated_conn(conn)
    {:ok, view, html} = live(conn, "/")
    assert html =~ "Analyze ticker"

    assert {:error, {:live_redirect, %{to: "/equities/MSFT"}}} =
             view
             |> form("form[phx-submit='jump_ticker']", %{"ticker" => " msft "})
             |> render_submit()
  end

  test "EquityWorkbenchLive renders saved AI memo, streams chart/fundamentals/SEC/news, toggles watchlist, and records Buy trade",
       %{conn: conn} do
    {user, conn} = authenticated_conn(conn)

    {:ok, saved_report} =
      Research.save_report(user.id, %{
        ticker: "AAPL",
        company_name: "Apple Inc.",
        provider: "anthropic",
        model: "claude-sonnet-4-6",
        action: "buy",
        conviction: "high",
        current_price: 235.50,
        fair_value_low: 240.0,
        fair_value_high: 270.0,
        currency: "USD",
        summary: "Durable ecosystem moat with expanding services margins.",
        report_json: %{
          "company_overview" => "Apple combines flagship hardware with high-margin services.",
          "valuation_analysis" => "Strong free cash flow conversion supports premium multiple.",
          "technical_timing" => "Healthy consolidation above SMA200.",
          "portfolio_fit" => "Well suited for a Growth investor profile.",
          "suggested_sizing" => "Start with a 5% tranche.",
          "bull_case" => ["Services growth", "Buyback yield"],
          "bear_case" => ["China smartphone competition"],
          "catalysts" => ["Next iPhone refresh cycle"],
          "risks" => ["Regulatory antitrust pressure"],
          "sources" => [%{"title" => "SEC 10-K", "url" => "https://www.sec.gov/test"}]
        }
      })

    {:ok, view, html} = live(conn, "/equities/AAPL")

    assert html =~ "Apple Inc."
    assert html =~ ~s(phx-hook="EquityCandleChart")
    assert html =~ "Durable ecosystem moat"
    assert html =~ "Services growth"
    assert html =~ "Informational research only"

    # Toggle Watchlist on
    html = view |> element("button[phx-click='toggle_watchlist']") |> render_click()
    assert html =~ "On Watchlist"
    assert Watchlist.get_by_ticker(user.id, "AAPL") != nil

    # Simulate async chart + technicals load
    start_ts = DateTime.to_unix(~U[2025-01-01 00:00:00Z])

    bars =
      for i <- 0..39 do
        ts = start_ts + i * 86_400
        {:ok, dt} = DateTime.from_unix(ts)

        %{
          time: dt |> DateTime.to_date() |> Date.to_iso8601(),
          timestamp: ts,
          open: 220.0 + i * 0.4,
          high: 222.0 + i * 0.4,
          low: 219.0 + i * 0.4,
          close: 221.0 + i * 0.4,
          adjclose: 221.0 + i * 0.4,
          volume: 45_000_000.0
        }
      end

    chart = %{
      ticker: "AAPL",
      company_name: "Apple Inc.",
      exchange: "NasdaqGS",
      currency: "USD",
      timeframe: "1y",
      regular_market_price: 236.6,
      day_change: 1.4,
      day_change_pct: 0.6,
      bars: bars
    }

    tech = Technicals.analyze("AAPL", bars) |> Technicals.strip_series_timestamps()
    send(view.pid, {:chart_loaded, "1y", {:ok, %{chart: chart, technicals: tech}}})
    assert render(view) =~ "Tech Signal"
    assert_push_event(view, "chart:update", %{ticker: "AAPL"})

    # Toggle Bollinger overlay
    view |> element("button[phx-value-overlay='bollinger']") |> render_click()
    assert_push_event(view, "chart:overlays", %{bollinger: true})

    # Simulate fundamentals, SEC, and news loads and switch tabs
    fundamentals = %{
      ticker: "AAPL",
      currency: "USD",
      profile: %{company_name: "Apple Inc.", sector: "Technology", industry: "Consumer Electronics"},
      valuation: %{
        market_cap: 3_500_000_000_000.0,
        trailing_pe: 34.5,
        price_to_book: 42.1,
        ev_to_ebitda: 26.2,
        fifty_two_week_low: 170.0,
        fifty_two_week_high: 260.0
      },
      financials: %{
        current_price: 236.6,
        revenue_growth: 11.2,
        gross_margins: 46.5,
        operating_margins: 31.8,
        profit_margins: 25.4,
        return_on_equity: 120.0,
        free_cashflow: 110_000_000_000.0,
        total_cash: 65_000_000_000.0,
        total_debt: 95_000_000_000.0,
        debt_to_equity: 145.0,
        current_ratio: 1.05
      },
      annual_history: []
    }

    sec = %{
      available: true,
      ticker: "AAPL",
      cik: "0000320193",
      entity_name: "Apple Inc.",
      filings: [%{form: "10-K", filing_date: "2024-11-01", description: "Annual Report", url: "https://www.sec.gov/10k"}],
      annual_financials: [%{period: "2024", revenue: 391_000_000_000.0, net_income: 93_700_000_000.0, operating_cash_flow: 118_000_000_000.0}],
      quarterly_financials: []
    }

    news = [
      %{title: "Apple unveils next-gen M5 silicon", publisher: "Reuters", link: "https://example.com/m5", published_at: "2026-01-12T10:00:00Z", source: "yahoo"}
    ]

    send(view.pid, {:fundamentals_loaded, {:ok, fundamentals}})
    send(view.pid, {:sec_loaded, {:ok, sec}})
    send(view.pid, {:news_loaded, {:ok, news}})

    fund_html = view |> element("button[phx-value-tab='fundamentals']") |> render_click()
    assert fund_html =~ "$3.50T"
    assert fund_html =~ "34.50×"
    assert fund_html =~ "CIK 0000320193"
    assert fund_html =~ "Annual Report"

    news_html = view |> element("button[phx-value-tab='news']") |> render_click()
    assert news_html =~ "Apple unveils next-gen M5 silicon"

    # Record a Buy trade from the Workbench modal and verify sync + report linkage
    view |> element("button[phx-click='open_trade_modal']") |> render_click()

    view
    |> form("#workbench-trade-modal form", %{
      "quantity" => "4",
      "price" => "236.60",
      "fees" => "1.50",
      "currency" => "USD",
      "executed_at" => "2025-01-20",
      "thesis_note" => "Initiating starter tranche"
    })
    |> render_submit()

    [pos] = Portfolio.list_equity_positions(user.id)
    assert pos.ticker == "AAPL"
    assert pos.quantity == 4.0

    [trade] = Portfolio.list_trades(user.id, ticker: "AAPL")
    assert trade.report_id == saved_report.id
    assert trade.thesis_note == "Initiating starter tranche"

    pos_html = view |> element("button[phx-value-tab='position']") |> render_click()
    assert pos_html =~ "Initiating starter tranche"
  end
end
