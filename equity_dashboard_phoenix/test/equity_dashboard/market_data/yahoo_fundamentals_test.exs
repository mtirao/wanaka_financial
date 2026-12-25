defmodule EquityDashboard.MarketData.YahooFundamentalsTest do
  use ExUnit.Case, async: true

  alias EquityDashboard.MarketData.{YahooFundamentals, YahooSession}

  @sample_summary_json Jason.encode!(%{
                         "quoteSummary" => %{
                           "result" => [
                             %{
                               "price" => %{
                                 "longName" => "Microsoft Corporation",
                                 "exchangeName" => "NasdaqGS",
                                 "currency" => "USD",
                                 "regularMarketPrice" => %{"raw" => 440.25},
                                 "marketCap" => %{"raw" => 3_270_000_000_000}
                               },
                               "assetProfile" => %{
                                 "sector" => "Technology",
                                 "industry" => "Software - Infrastructure",
                                 "country" => "United States",
                                 "city" => "Redmond",
                                 "website" => "https://www.microsoft.com",
                                 "fullTimeEmployees" => 228_000,
                                 "longBusinessSummary" => "Microsoft develops cloud and productivity software."
                               },
                               "summaryDetail" => %{
                                 "trailingPE" => %{"raw" => 34.2},
                                 "forwardPE" => %{"raw" => 29.8},
                                 "beta" => %{"raw" => 0.91},
                                 "dividendYield" => %{"raw" => 0.0072},
                                 "payoutRatio" => %{"raw" => 0.245},
                                 "fiftyTwoWeekHigh" => %{"raw" => 468.35},
                                 "fiftyTwoWeekLow" => %{"raw" => 366.50}
                               },
                               "defaultKeyStatistics" => %{
                                 "pegRatio" => %{"raw" => 2.1},
                                 "priceToBook" => %{"raw" => 11.4},
                                 "enterpriseToEbitda" => %{"raw" => 23.5},
                                 "shortPercentOfFloat" => %{"raw" => 0.0068}
                               },
                               "financialData" => %{
                                 "currentPrice" => %{"raw" => 440.25},
                                 "revenueGrowth" => %{"raw" => 0.16},
                                 "earningsGrowth" => %{"raw" => 0.105},
                                 "grossMargins" => %{"raw" => 0.695},
                                 "operatingMargins" => %{"raw" => 0.446},
                                 "profitMargins" => %{"raw" => 0.358},
                                 "returnOnEquity" => %{"raw" => 0.362},
                                 "freeCashflow" => %{"raw" => 74_000_000_000},
                                 "totalCash" => %{"raw" => 78_000_000_000},
                                 "totalDebt" => %{"raw" => 96_000_000_000},
                                 "debtToEquity" => %{"raw" => 33.4},
                                 "targetMeanPrice" => %{"raw" => 505.0},
                                 "targetLowPrice" => %{"raw" => 430.0},
                                 "targetHighPrice" => %{"raw" => 550.0},
                                 "recommendationKey" => "strong_buy",
                                 "recommendationMean" => %{"raw" => 1.4},
                                 "numberOfAnalystOpinions" => %{"raw" => 52}
                               },
                               "calendarEvents" => %{
                                 "earnings" => %{
                                   "earningsDate" => [%{"fmt" => "2025-04-29"}]
                                 }
                               },
                               "earningsHistory" => %{
                                 "history" => [
                                   %{
                                     "quarter" => %{"fmt" => "2024-12-31"},
                                     "period" => "-1q",
                                     "epsActual" => %{"raw" => 3.23},
                                     "epsEstimate" => %{"raw" => 3.11},
                                     "epsDifference" => %{"raw" => 0.12},
                                     "surprisePercent" => %{"raw" => 0.0386}
                                   }
                                 ]
                               }
                             }
                           ]
                         }
                       })

  test "parse_quote_summary extracts profile, valuation, financials, analyst targets, and earnings" do
    {:ok, data} = YahooFundamentals.parse_quote_summary(@sample_summary_json, "MSFT")

    assert data.ticker == "MSFT"
    assert data.currency == "USD"
    assert data.profile.company_name == "Microsoft Corporation"
    assert data.profile.sector == "Technology"
    assert data.profile.employees == 228_000
    assert data.valuation.trailing_pe == 34.2
    assert data.valuation.dividend_yield == 0.72
    assert data.financials.revenue_growth == 16.0
    assert data.financials.operating_margins == 44.6
    assert data.analyst.target_mean == 505.0
    assert data.analyst.recommendation_key == "strong_buy"
    assert data.analyst.analyst_count == 52
    assert data.earnings.next_earnings_date == "2025-04-29"
    assert [%{quarter: "2024-12-31", eps_actual: 3.23, surprise_pct: 3.86}] = data.earnings.history
  end

  test "YahooSession.extract_cookie_header builds clean Cookie string from Set-Cookie headers" do
    headers = %{
      "set-cookie" => [
        "A3=d=AQABB; Expires=Wed, 25 Dec 2027 00:00:00 GMT; Path=/; Secure",
        "B=abc123; Path=/"
      ]
    }

    assert YahooSession.extract_cookie_header(headers) == "A3=d=AQABB; B=abc123"
  end

  test "fetch uses cookie + crumb and parses quoteSummary response" do
    plug = fn conn ->
      assert conn.query_string =~ "crumb=test_crumb_99"
      Plug.Conn.send_resp(conn, 200, @sample_summary_json)
    end

    {:ok, data} =
      YahooFundamentals.fetch("msft",
        req_options: [plug: plug, yahoo_creds: %{cookie: "A3=xyz", crumb: "test_crumb_99"}]
      )

    assert data.profile.company_name == "Microsoft Corporation"
  end

  test "crumb-free fetch parses fundamentals-timeseries, search profile, and chart metadata" do
    ts_json =
      Jason.encode!(%{
        "timeseries" => %{
          "result" => [
            %{
              "meta" => %{"type" => ["quarterlyPeRatio"]},
              "quarterlyPeRatio" => [%{"asOfDate" => "2026-09-30", "reportedValue" => %{"raw" => 13.98}}]
            },
            %{
              "meta" => %{"type" => ["quarterlyPbRatio"]},
              "quarterlyPbRatio" => [%{"asOfDate" => "2026-09-30", "reportedValue" => %{"raw" => 1.61}}]
            },
            %{
              "meta" => %{"type" => ["quarterlyOrdinarySharesNumber"]},
              "quarterlyOrdinarySharesNumber" => [%{"asOfDate" => "2026-09-30", "reportedValue" => %{"raw" => 15_000_000_000}}]
            },
            %{
              "meta" => %{"type" => ["trailingOperatingRevenue"]},
              "trailingOperatingRevenue" => [%{"asOfDate" => "2026-06-30", "currencyCode" => "EUR", "reportedValue" => %{"raw" => 60_000_000_000}}]
            },
            %{
              "meta" => %{"type" => ["trailingNetIncome"]},
              "trailingNetIncome" => [%{"asOfDate" => "2026-06-30", "currencyCode" => "EUR", "reportedValue" => %{"raw" => 15_000_000_000}}]
            },
            %{
              "meta" => %{"type" => ["annualOperatingRevenue"]},
              "annualOperatingRevenue" => [
                %{"asOfDate" => "2024-12-31", "currencyCode" => "EUR", "reportedValue" => %{"raw" => 50_000_000_000}},
                %{"asOfDate" => "2025-12-31", "currencyCode" => "EUR", "reportedValue" => %{"raw" => 60_000_000_000}}
              ]
            }
          ]
        }
      })

    search_json =
      Jason.encode!(%{
        "quotes" => [
          %{"symbol" => "SAN.MC", "longname" => "Banco Santander, S.A.", "exchDisp" => "Madrid", "sector" => "Financial Services", "industry" => "Banks - Diversified"}
        ]
      })

    chart_json =
      Jason.encode!(%{
        "chart" => %{
          "result" => [
            %{
              "meta" => %{"symbol" => "SAN.MC", "currency" => "EUR", "regularMarketPrice" => 5.5, "fiftyTwoWeekHigh" => 6.0, "fiftyTwoWeekLow" => 3.8},
              "timestamp" => [1_768_000_000],
              "indicators" => %{
                "quote" => [%{"open" => [5.4], "high" => [5.6], "low" => [5.3], "close" => [5.5], "volume" => [10_000_000]}]
              }
            }
          ]
        }
      })

    plug = fn conn ->
      cond do
        String.contains?(conn.request_path, "fundamentals-timeseries") ->
          Plug.Conn.send_resp(conn, 200, ts_json)

        String.contains?(conn.request_path, "/v1/finance/search") ->
          Plug.Conn.send_resp(conn, 200, search_json)

        true ->
          Plug.Conn.send_resp(conn, 200, chart_json)
      end
    end

    {:ok, data} = YahooFundamentals.fetch("SAN.MC", req_options: [plug: plug])
    assert data.source == "yahoo_timeseries"
    assert data.currency == "EUR"
    assert data.profile.company_name == "Banco Santander, S.A."
    assert data.profile.sector == "Financial Services"
    assert data.valuation.trailing_pe == 13.98
    assert data.valuation.price_to_book == 1.61
    assert data.valuation.market_cap == 82_500_000_000.0
    assert data.financials.profit_margins == 25.0
    assert data.financials.revenue_growth == 20.0
    assert length(data.annual_history) == 2
  end
end
