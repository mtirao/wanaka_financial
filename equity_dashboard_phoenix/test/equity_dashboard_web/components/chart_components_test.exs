defmodule EquityDashboardWeb.ChartComponentsTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest

  alias EquityDashboard.MarketData.Technicals
  alias EquityDashboardWeb.ChartComponents

  test "build_candle_payload produces TradingView v5 bars, indicator series, and aligned trade markers" do
    start_ts = DateTime.to_unix(~U[2025-01-01 00:00:00Z])

    bars =
      for i <- 0..39 do
        ts = start_ts + i * 86_400
        {:ok, dt} = DateTime.from_unix(ts)

        %{
          time: dt |> DateTime.to_date() |> Date.to_iso8601(),
          timestamp: ts,
          open: 100.0 + i * 0.5,
          high: 102.0 + i * 0.5,
          low: 99.0 + i * 0.5,
          close: 101.0 + i * 0.5,
          adjclose: 101.0 + i * 0.5,
          volume: 1_200_000.0
        }
      end

    chart = %{ticker: "AAPL", currency: "USD", timeframe: "3mo", bars: bars}
    technicals = Technicals.analyze("AAPL", bars) |> Technicals.strip_series_timestamps()

    trades = [
      %{side: "sell", quantity: Decimal.new("3"), executed_at: ~D[2025-01-25]},
      %{side: "buy", quantity: Decimal.new("10"), executed_at: ~D[2025-01-10]},
      # Out-of-window trade should be skipped cleanly
      %{side: "buy", quantity: Decimal.new("5"), executed_at: ~D[2020-05-01]}
    ]

    payload = ChartComponents.build_candle_payload(chart, technicals, avg_cost: 105.25, trades: trades)

    assert payload.ticker == "AAPL"
    assert payload.avg_cost == 105.25
    assert length(payload.bars) == 40
    assert length(payload.series.sma20) == 21
    assert length(payload.trade_markers) == 2

    [m1, m2] = payload.trade_markers
    assert m1.time == "2025-01-10"
    assert m1.shape == "arrowUp"
    assert m1.text == "B 10"
    assert m2.time == "2025-01-25"
    assert m2.shape == "arrowDown"
    assert m2.text == "S 3"
  end

  test "equity_candle_chart renders hook, timeframe controls, overlay toggles, and sub-panes" do
    html =
      render_component(&ChartComponents.equity_candle_chart/1,
        id: "test-candle-chart",
        timeframe: "6mo",
        payload: %{ticker: "AAPL", currency: "USD", bars: [], series: %{}, avg_cost: 150.0, trade_markers: []}
      )

    assert html =~ ~s(phx-hook="EquityCandleChart")
    assert html =~ "SMA 20/50/200"
    assert html =~ "Bollinger"
    assert html =~ "RSI(14)"
    assert html =~ "MACD"
    assert html =~ "data-main-pane"
    assert html =~ "data-rsi-pane"
    assert html =~ "data-macd-pane"
  end

  test "portfolio_allocation_chart builds SVG donut slices and flags concentration > 20%" do
    positions = [
      %{ticker: "AAPL", position_base: 7500.0},
      %{ticker: "MSFT", position_base: 2500.0}
    ]

    slices = ChartComponents.build_donut_slices(positions)
    assert length(slices) == 2
    assert hd(slices).weight_pct == 75.0

    html =
      render_component(&ChartComponents.portfolio_allocation_chart/1,
        positions: positions,
        total_equity_base: 10_000.0,
        base_currency: "USD",
        actual_equity_pct: 64.0,
        target_equity_pct: 80,
        allocation_gap_pct: -16.0
      )

    assert html =~ "Equity Concentration &amp; Target Mix"
    assert html =~ "Concentrated"
    assert html =~ "64.0% actual"
    assert html =~ "80% target"
  end
end
