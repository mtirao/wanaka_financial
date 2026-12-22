defmodule PersonalFinancialWeb.EquityValuationLiveTest do
  use PersonalFinancialWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias PersonalFinancial.{Equities.Service, Holdings, InvestorProfiles}

  setup do
    orig = Application.get_env(:personal_financial, :equity)
    bars = for i <- 1..60, do: %{close: 100.0 + i * 0.5, volume: 1_500_000.0}

    Application.put_env(:personal_financial, :equity,
      period: "6mo",
      interval: "1d",
      cache_ttl_seconds: 60,
      stale_cache_ttl_seconds: 60,
      max_concurrency: 2,
      ai_enabled: false,
      fetch_fn: fn
        "NOPE", _, _ -> {:error, :not_found}
        _ticker, _, _ -> {:ok, bars}
      end
    )

    Service.clear_cache()

    on_exit(fn ->
      Application.put_env(:personal_financial, :equity, orig)
      Service.clear_cache()
    end)

    :ok
  end

  defp sign_in_conn(conn, user) do
    {token, _session} = create_session_fixture(user)
    with_session_cookie(conn, token)
  end

  test "fetches Yahoo Finance quote when creating an equity asset and displays position total (shares * price)", %{conn: conn} do
    {user, _} = create_user_fixture()
    {:ok, _} = InvestorProfiles.assess(user.id, valid_assessment_payload())

    {:ok, view, _html} = live(sign_in_conn(conn, user), "/assets")
    view |> element("button", "+ Add Asset") |> render_click()

    view
    |> form("#add-holding-form", %{"name" => "AAPL", "category" => "equity"})
    |> render_change()

    view
    |> form("#add-holding-form", %{"quantity" => "10"})
    |> render_change()

    # Click Fetch Yahoo price -> async message populates 130.00
    view |> element("button[phx-click='fetch_quote']") |> render_click()
    html_after_quote = render(view)
    assert html_after_quote =~ "AAPL latest close: 130.00"
    assert html_after_quote =~ ~s(value="130.00")

    view
    |> form("#add-holding-form", %{
      "name" => "AAPL",
      "category" => "equity",
      "currency" => "USD",
      "quantity" => "10",
      "value" => "130.00",
      "valued_at" => Date.to_iso8601(Date.utc_today())
    })
    |> render_submit()

    # Position total = 10 shares * $130.00 = $1,300.00
    rendered = render(view)
    assert rendered =~ "AAPL"
    assert rendered =~ "$1,300.00"
    assert rendered =~ "10 shares"
    assert rendered =~ "$130.00/sh"
  end

  test "opens Equity Insights modal on AssetDetailLive and applies market close valuation in one click", %{conn: conn} do
    {user, _} = create_user_fixture()
    {:ok, _} = InvestorProfiles.assess(user.id, valid_assessment_payload())

    {:ok, asset} =
      Holdings.create_asset(user.id, %{
        "kind" => "asset",
        "name" => "MSFT",
        "category" => "equity",
        "currency" => "USD",
        "quantity" => 5,
        "value" => 110.0,
        "valuedAt" => "2026-01-10"
      })

    {:ok, view, html} = live(sign_in_conn(conn, user), "/assets/#{asset.id}")
    # Initial total position value = 5 * $110 = $550.00
    assert html =~ "$550.00"
    assert html =~ "Equity insights"

    # Open insights modal (fetches stubbed close = $130.00)
    view |> element("button[phx-click='open_insights']") |> render_click()
    insights_html = render(view)
    assert insights_html =~ "MSFT insights"
    assert insights_html =~ "$130.00"
    assert insights_html =~ "$650.00"
    assert insights_html =~ "RSI (14)"
    assert insights_html =~ "Update value to $130.00"

    # One-click update records today's valuation and updates position total to $650.00
    updated_html = view |> element("button[phx-click='apply_market_close']") |> render_click()
    assert updated_html =~ "Updated MSFT share price to $130.00"
    assert updated_html =~ "$650.00"
    assert updated_html =~ "Valuation history (2)"
    assert updated_html =~ "Market close (MSFT"

    # Also verify Fetch Yahoo price button inside Record Valuation modal
    view |> element("button[phx-click='close_modal']") |> render_click()
    view |> element("button[phx-click='open_add_val']") |> render_click()
    view |> element("button[phx-click='fetch_quote_for_val']") |> render_click()
    val_modal_html = render(view)
    assert val_modal_html =~ ~s(value="130.00")
    assert val_modal_html =~ "Market close (MSFT"
  end

  test "MarketData.parse_yahoo_chart prefers adjclose and falls back to raw close" do
    payload =
      Jason.encode!(%{
        "chart" => %{
          "result" => [
            %{
              "indicators" => %{
                "quote" => [%{"close" => [100.0, 105.0, nil], "volume" => [1000, nil, 500]}],
                "adjclose" => [%{"adjclose" => [98.5, nil, nil]}]
              }
            }
          ]
        }
      })

    {:ok, bars} = PersonalFinancial.Equities.MarketData.parse_yahoo_chart(payload)
    assert bars == [%{close: 98.5, volume: 1000.0}, %{close: 105.0, volume: 0.0}]
  end
end
