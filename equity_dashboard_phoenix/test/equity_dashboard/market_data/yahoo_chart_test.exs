defmodule EquityDashboard.MarketData.YahooChartTest do
  use ExUnit.Case, async: true

  alias EquityDashboard.MarketData.YahooChart

  @sample_chart_json Jason.encode!(%{
                       "chart" => %{
                         "result" => [
                           %{
                             "meta" => %{
                               "symbol" => "AAPL",
                               "longName" => "Apple Inc.",
                               "fullExchangeName" => "NasdaqGS",
                               "instrumentType" => "EQUITY",
                               "currency" => "USD",
                               "regularMarketPrice" => 235.50,
                               "chartPreviousClose" => 230.00,
                               "fiftyTwoWeekHigh" => 260.10,
                               "fiftyTwoWeekLow" => 164.08
                             },
                             "timestamp" => [1_735_776_000, 1_735_862_400, 1_735_862_400, 1_735_948_800],
                             "indicators" => %{
                               "quote" => [
                                 %{
                                   "open" => [228.0, 230.0, 230.5, 233.0],
                                   "high" => [231.0, 233.0, 234.0, 236.5],
                                   "low" => [227.5, 229.0, 230.0, 232.0],
                                   "close" => [230.0, 232.0, 232.5, 235.5],
                                   "volume" => [40_000_000, 42_000_000, 43_000_000, 50_000_000]
                                 }
                               ],
                               "adjclose" => [
                                 %{"adjclose" => [229.5, 231.5, 232.0, 235.5]}
                               ]
                             }
                           }
                         ]
                       }
                     })

  test "parse_chart deduplicates dates, keeps OHLC integrity, and computes day change" do
    {:ok, chart} = YahooChart.parse_chart(@sample_chart_json, ticker: "AAPL", timeframe: "1mo", interval: "1d")

    assert chart.ticker == "AAPL"
    assert chart.company_name == "Apple Inc."
    assert chart.currency == "USD"
    assert length(chart.bars) == 3
    assert Enum.map(chart.bars, & &1.time) == ["2025-01-02", "2025-01-03", "2025-01-04"]
    assert Enum.at(chart.bars, 1).close == 232.5
    assert chart.day_change == 3.0
    assert chart.day_change_pct == 1.29
  end

  test "parse_chart scales GBp pence quotes to GBP" do
    gbp_json =
      Jason.encode!(%{
        "chart" => %{
          "result" => [
            %{
              "meta" => %{
                "symbol" => "AZN.L",
                "currency" => "GBp",
                "regularMarketPrice" => 11250.0,
                "chartPreviousClose" => 11000.0
              },
              "timestamp" => [1_735_776_000],
              "indicators" => %{
                "quote" => [
                  %{"open" => [11100], "high" => [11300], "low" => [11050], "close" => [11250], "volume" => [100_000]}
                ]
              }
            }
          ]
        }
      })

    {:ok, chart} = YahooChart.parse_chart(gbp_json, ticker: "AZN.L")
    assert chart.currency == "GBP"
    assert chart.regular_market_price == 112.5
    assert hd(chart.bars).close == 112.5
  end

  test "parse_search_quotes filters equities and ETFs cleanly" do
    raw =
      Jason.encode!(%{
        "quotes" => [
          %{"symbol" => "SAN.MC", "longname" => "Banco Santander, S.A.", "exchDisp" => "Madrid", "quoteType" => "EQUITY"},
          %{"symbol" => "EURUSD=X", "shortname" => "EUR/USD", "quoteType" => "CURRENCY"},
          %{"symbol" => "VOO", "shortname" => "Vanguard S&P 500 ETF", "exchDisp" => "NYSEArca", "quoteType" => "ETF"}
        ]
      })

    {:ok, quotes} = YahooChart.parse_search_quotes(raw)
    assert Enum.map(quotes, & &1.ticker) == ["SAN.MC", "VOO"]
  end

  test "fetch_chart falls back from query1 429 to query2 200" do
    plug = fn conn ->
      case conn.host do
        "query1.finance.yahoo.com" ->
          Plug.Conn.send_resp(conn, 429, "rate limited")

        "query2.finance.yahoo.com" ->
          Plug.Conn.send_resp(conn, 200, @sample_chart_json)
      end
    end

    {:ok, chart} = YahooChart.fetch_chart("aapl", "1mo", req_options: [plug: plug])
    assert chart.ticker == "AAPL"
    assert length(chart.bars) == 3

    {:ok, quote_data} = YahooChart.fetch_quote("aapl", req_options: [plug: plug], today: ~D[2025-01-10])
    assert quote_data.price == 235.5
    assert quote_data.as_of == ~D[2025-01-04]
  end
end
