defmodule EquityDashboard.MarketData.YahooFundamentals do
  @moduledoc """
  Fetches company-level profile, valuation multiples, financial health ratios,
  growth metrics, and multi-year financial history from Yahoo Finance.

  Primary path uses Yahoo's crumb-free `/ws/fundamentals-timeseries/v1/finance/timeseries`
  combined with `/v1/finance/search` and `/v8/finance/chart` metadata — working reliably
  for both US and international tickers (e.g. `AAPL`, `SAN.MC`, `YPFD.BA`) without
  triggering Yahoo's aggressive `/v1/test/getcrumb` HTTP 429 throttling.

  Also includes a full parser for `v10/finance/quoteSummary` when cookie/crumb credentials
  are explicitly supplied or requested via `source: :quote_summary`.
  """

  alias EquityDashboard.MarketData.{Cache, YahooChart, YahooSession}

  @yahoo_hosts ["query1.finance.yahoo.com", "query2.finance.yahoo.com"]
  @modules "assetProfile,summaryDetail,defaultKeyStatistics,financialData,calendarEvents,earningsHistory,price"
  @ttl_ms 60 * 60_000

  @timeseries_types [
    "quarterlyPeRatio",
    "quarterlyPbRatio",
    "quarterlyPsRatio",
    "quarterlyEnterprisesValueEBITDARatio",
    "trailingEnterprisesValueRevenueRatio",
    "quarterlyOrdinarySharesNumber",
    "quarterlyShareIssued",
    "quarterlyTotalAssets",
    "quarterlyCurrentAssets",
    "quarterlyCurrentLiabilities",
    "quarterlyStockholdersEquity",
    "quarterlyTotalDebt",
    "quarterlyCashAndCashEquivalents",
    "trailingOperatingRevenue",
    "annualOperatingRevenue",
    "trailingGrossProfit",
    "trailingOperatingIncome",
    "trailingNetIncome",
    "annualNetIncome",
    "trailingFreeCashFlow",
    "annualFreeCashFlow",
    "trailingOperatingCashFlow"
  ]

  @doc """
  Fetches normalized company fundamentals for `ticker`.
  """
  def fetch(ticker, opts \\ []) when is_binary(ticker) do
    clean_ticker = ticker |> String.trim() |> String.upcase()
    req_opts = Keyword.get(opts, :req_options, [])
    source = Keyword.get(opts, :source, :auto)
    cache_key = {:yahoo_fundamentals, clean_ticker}

    fetcher = fn ->
      cond do
        source == :quote_summary or Keyword.has_key?(req_opts, :yahoo_creds) ->
          do_fetch_quote_summary(clean_ticker, req_opts, true)

        true ->
          do_fetch_crumb_free(clean_ticker, req_opts)
      end
    end

    if req_opts != [] do
      fetcher.()
    else
      Cache.fetch(cache_key, @ttl_ms, fetcher, opts)
    end
  end

  # ------------------------------------------------------------------ Crumb-Free Path

  defp do_fetch_crumb_free(ticker, req_opts) do
    ts_task = Task.async(fn -> fetch_timeseries(ticker, req_opts) end)
    search_task = Task.async(fn -> fetch_search_profile(ticker, req_opts) end)
    chart_task = Task.async(fn -> YahooChart.fetch_chart(ticker, "5d", req_options: req_opts) end)

    ts_res = Task.await(ts_task, 15_000)
    search_res = Task.await(search_task, 15_000)
    chart_res = Task.await(chart_task, 15_000)

    case {ts_res, chart_res} do
      {{:ok, ts_map}, {:ok, chart}} ->
        profile_meta =
          case search_res do
            {:ok, meta} -> meta
            _ -> %{}
          end

        {:ok, build_from_timeseries(ticker, ts_map, profile_meta, chart)}

      {{:ok, ts_map}, _} ->
        profile_meta =
          case search_res do
            {:ok, meta} -> meta
            _ -> %{}
          end

        {:ok, build_from_timeseries(ticker, ts_map, profile_meta, nil)}

      {_, {:ok, chart}} ->
        profile_meta =
          case search_res do
            {:ok, meta} -> meta
            _ -> %{}
          end

        {:ok, build_from_timeseries(ticker, %{}, profile_meta, chart)}

      {{:error, reason}, _} ->
        {:error, reason}
    end
  end

  defp fetch_timeseries(ticker, req_opts) do
    now = System.os_time(:second)
    # 5 years back to capture 4 annual reports + 5 quarterly snapshots
    period1 = now - 5 * 365 * 86_400
    period2 = now + 86_400
    types_param = Enum.join(@timeseries_types, ",")

    Enum.reduce_while(@yahoo_hosts, {:error, {:unavailable, "Yahoo fundamentals network error"}}, fn host, _acc ->
      url =
        "https://#{host}/ws/fundamentals-timeseries/v1/finance/timeseries/#{URI.encode_www_form(ticker)}?type=#{URI.encode_www_form(types_param)}&period1=#{period1}&period2=#{period2}"

      case Req.get(
             [
               url: url,
               headers: [{"user-agent", YahooSession.user_agent()}, {"accept", "application/json"}],
               receive_timeout: 12_000,
               decode_body: false,
               retry: false
             ] ++ req_opts
           ) do
        {:ok, %{status: 200, body: body}} when is_binary(body) ->
          {:halt, parse_timeseries(body)}

        {:ok, %{status: 404}} ->
          {:halt, {:error, {:not_found, "Fundamentals not found for #{ticker}"}}}

        {:ok, %{status: 429}} ->
          {:cont, {:error, {:rate_limited, "Yahoo fundamentals rate limited (HTTP 429)"}}}

        {:ok, %{status: status}} ->
          {:cont, {:error, {:unavailable, "Yahoo fundamentals HTTP #{status}"}}}

        {:error, _} ->
          {:cont, {:error, {:unavailable, "Yahoo fundamentals network error"}}}
      end
    end)
  end

  defp fetch_search_profile(ticker, req_opts) do
    Enum.reduce_while(@yahoo_hosts, {:error, :unavailable}, fn host, _acc ->
      url =
        "https://#{host}/v1/finance/search?q=#{URI.encode_www_form(ticker)}&quotesCount=5&newsCount=0"

      case Req.get(
             [
               url: url,
               headers: [{"user-agent", YahooSession.user_agent()}, {"accept", "application/json"}],
               receive_timeout: 8_000,
               decode_body: false,
               retry: false
             ] ++ req_opts
           ) do
        {:ok, %{status: 200, body: body}} when is_binary(body) ->
          {:halt, parse_search_profile(body, ticker)}

        _ ->
          {:cont, {:error, :unavailable}}
      end
    end)
  end

  @doc """
  Pure parser for Yahoo `/ws/fundamentals-timeseries/v1/finance/timeseries` JSON.
  Returns a map of `metric_name => [%{as_of: "YYYY-MM-DD", currency: "USD", value: float}, ...]`.
  """
  def parse_timeseries(raw) when is_binary(raw) do
    with {:ok, %{"timeseries" => %{"result" => results}}} when is_list(results) <- Jason.decode(raw) do
      parsed =
        Enum.reduce(results, %{}, fn entry, acc ->
          type =
            case get_in(entry, ["meta", "type"]) do
              [t | _] when is_binary(t) -> t
              _ -> nil
            end

          values =
            if type do
              (Map.get(entry, type) || [])
              |> Enum.flat_map(fn
                %{"reportedValue" => %{"raw" => v}} = row when is_number(v) ->
                  [
                    %{
                      as_of: row["asOfDate"],
                      currency: row["currencyCode"],
                      value: v * 1.0
                    }
                  ]

                _ ->
                  []
              end)
              |> Enum.sort_by(&(&1.as_of || ""))
            else
              []
            end

          if type && values != [] do
            Map.put(acc, type, values)
          else
            acc
          end
        end)

      {:ok, parsed}
    else
      _ -> {:error, :invalid_payload}
    end
  end

  defp parse_search_profile(raw, ticker) do
    up = String.upcase(ticker)

    case Jason.decode(raw) do
      {:ok, %{"quotes" => quotes}} when is_list(quotes) ->
        match =
          Enum.find(quotes, fn q -> String.upcase(to_string(q["symbol"] || "")) == up end) ||
            List.first(quotes)

        case match do
          %{} = q ->
            {:ok,
             %{
               company_name: q["longname"] || q["shortname"] || up,
               exchange: q["exchDisp"] || q["exchange"],
               sector: q["sectorDisp"] || q["sector"],
               industry: q["industryDisp"] || q["industry"]
             }}

          _ ->
            {:ok, %{}}
        end

      _ ->
        {:ok, %{}}
    end
  end

  @doc false
  def build_from_timeseries(ticker, ts_map, profile_meta, chart) do
    price = chart && chart.regular_market_price
    currency = (chart && chart.currency) || first_currency(ts_map) || "USD"

    shares =
      latest_ts_val(ts_map, "quarterlyOrdinarySharesNumber") ||
        latest_ts_val(ts_map, "quarterlyShareIssued")

    market_cap =
      if is_number(price) and is_number(shares) and shares > 0 do
        Float.round(price * shares, 2)
      end

    revenue = latest_ts_val(ts_map, "trailingOperatingRevenue") || latest_ts_val(ts_map, "annualOperatingRevenue")
    gross_profit = latest_ts_val(ts_map, "trailingGrossProfit")
    operating_income = latest_ts_val(ts_map, "trailingOperatingIncome")
    net_income = latest_ts_val(ts_map, "trailingNetIncome") || latest_ts_val(ts_map, "annualNetIncome")
    fcf = latest_ts_val(ts_map, "trailingFreeCashFlow") || latest_ts_val(ts_map, "annualFreeCashFlow")
    ocf = latest_ts_val(ts_map, "trailingOperatingCashFlow")
    total_cash = latest_ts_val(ts_map, "quarterlyCashAndCashEquivalents")
    total_debt = latest_ts_val(ts_map, "quarterlyTotalDebt")
    equity = latest_ts_val(ts_map, "quarterlyStockholdersEquity")
    total_assets = latest_ts_val(ts_map, "quarterlyTotalAssets")
    current_assets = latest_ts_val(ts_map, "quarterlyCurrentAssets")
    current_liabilities = latest_ts_val(ts_map, "quarterlyCurrentLiabilities")

    enterprise_value =
      if is_number(market_cap) do
        Float.round(market_cap + (total_debt || 0.0) - (total_cash || 0.0), 2)
      end

    trailing_pe =
      latest_ts_val(ts_map, "quarterlyPeRatio") ||
        safe_div(market_cap, net_income)

    price_to_book =
      latest_ts_val(ts_map, "quarterlyPbRatio") ||
        safe_div(market_cap, equity)

    price_to_sales =
      latest_ts_val(ts_map, "quarterlyPsRatio") ||
        safe_div(market_cap, revenue)

    ev_to_ebitda = latest_ts_val(ts_map, "quarterlyEnterprisesValueEBITDARatio")
    ev_to_revenue = latest_ts_val(ts_map, "trailingEnterprisesValueRevenueRatio") || safe_div(enterprise_value, revenue)

    revenue_growth = yoy_growth_pct(ts_map["annualOperatingRevenue"])
    earnings_growth = yoy_growth_pct(ts_map["annualNetIncome"])

    gross_margins = ratio_pct(gross_profit, revenue)
    operating_margins = ratio_pct(operating_income, revenue)
    profit_margins = ratio_pct(net_income, revenue)
    roe = ratio_pct(net_income, equity)
    roa = ratio_pct(net_income, total_assets)
    debt_to_equity = ratio_pct(total_debt, equity)
    current_ratio = safe_div(current_assets, current_liabilities)

    company_name =
      Map.get(profile_meta, :company_name) ||
        (chart && chart.company_name) ||
        ticker

    %{
      ticker: String.upcase(ticker),
      currency: currency,
      source: "yahoo_timeseries",
      profile: %{
        company_name: company_name,
        exchange: Map.get(profile_meta, :exchange) || (chart && chart.exchange),
        sector: Map.get(profile_meta, :sector),
        industry: Map.get(profile_meta, :industry),
        country: nil,
        city: nil,
        website: nil,
        employees: nil,
        business_summary: nil
      },
      valuation: %{
        market_cap: market_cap,
        enterprise_value: enterprise_value,
        trailing_pe: maybe_round(trailing_pe, 2),
        forward_pe: nil,
        peg_ratio: nil,
        price_to_book: maybe_round(price_to_book, 2),
        price_to_sales: maybe_round(price_to_sales, 2),
        ev_to_ebitda: maybe_round(ev_to_ebitda, 2),
        ev_to_revenue: maybe_round(ev_to_revenue, 2),
        beta: nil,
        fifty_two_week_high: chart && chart.fifty_two_week_high,
        fifty_two_week_low: chart && chart.fifty_two_week_low,
        dividend_yield: nil,
        payout_ratio: nil,
        short_pct_of_float: nil,
        shares_outstanding: shares
      },
      financials: %{
        current_price: price,
        revenue_growth: revenue_growth,
        earnings_growth: earnings_growth,
        gross_margins: gross_margins,
        operating_margins: operating_margins,
        ebitda_margins: nil,
        profit_margins: profit_margins,
        return_on_equity: roe,
        return_on_assets: roa,
        free_cashflow: fcf,
        operating_cashflow: ocf,
        total_revenue: revenue,
        total_cash: total_cash,
        total_debt: total_debt,
        debt_to_equity: debt_to_equity,
        current_ratio: maybe_round(current_ratio, 2),
        quick_ratio: nil
      },
      analyst: %{
        target_mean: nil,
        target_low: nil,
        target_high: nil,
        target_median: nil,
        recommendation_key: nil,
        recommendation_mean: nil,
        analyst_count: nil
      },
      earnings: %{
        next_earnings_date: nil,
        ex_dividend_date: nil,
        history: []
      },
      annual_history: merge_annual_timeseries(ts_map)
    }
  end

  defp latest_ts_val(ts_map, key) do
    case Map.get(ts_map, key) do
      list when is_list(list) and list != [] -> List.last(list).value
      _ -> nil
    end
  end

  defp first_currency(ts_map) do
    ts_map
    |> Map.values()
    |> List.flatten()
    |> Enum.find_value(fn item -> item.currency end)
  end

  defp yoy_growth_pct(list) when is_list(list) and length(list) >= 2 do
    [prev, curr] = Enum.take(list, -2)

    if is_number(prev.value) and prev.value > 0 and is_number(curr.value) do
      Float.round((curr.value - prev.value) / abs(prev.value) * 100.0, 2)
    end
  end

  defp yoy_growth_pct(_), do: nil

  defp ratio_pct(num, den) when is_number(num) and is_number(den) and den > 0 do
    Float.round(num / den * 100.0, 2)
  end

  defp ratio_pct(_, _), do: nil

  defp safe_div(num, den) when is_number(num) and is_number(den) and den > 0 do
    Float.round(num / den, 4)
  end

  defp safe_div(_, _), do: nil

  defp maybe_round(nil, _), do: nil
  defp maybe_round(x, d) when is_number(x), do: Float.round(x * 1.0, d)

  defp merge_annual_timeseries(ts_map) do
    rev_map = Map.new(ts_map["annualOperatingRevenue"] || [], &{String.slice(&1.as_of || "", 0, 4), &1.value})
    ni_map = Map.new(ts_map["annualNetIncome"] || [], &{String.slice(&1.as_of || "", 0, 4), &1.value})
    fcf_map = Map.new(ts_map["annualFreeCashFlow"] || [], &{String.slice(&1.as_of || "", 0, 4), &1.value})

    (Map.keys(rev_map) ++ Map.keys(ni_map) ++ Map.keys(fcf_map))
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.take(-5)
    |> Enum.map(fn year ->
      %{
        period: year,
        revenue: Map.get(rev_map, year),
        net_income: Map.get(ni_map, year),
        free_cashflow: Map.get(fcf_map, year)
      }
    end)
  end

  # ------------------------------------------------------------------ Optional QuoteSummary Path

  defp do_fetch_quote_summary(ticker, req_opts, allow_refresh?) do
    creds_result =
      if req_opts != [] do
        Keyword.get(req_opts, :yahoo_creds)
        |> case do
          %{cookie: _, crumb: _} = creds -> {:ok, creds}
          _ -> YahooSession.get_credentials(req_options: req_opts)
        end
      else
        YahooSession.get_credentials()
      end

    case creds_result do
      {:ok, %{cookie: cookie, crumb: crumb}} ->
        clean_req_opts = Keyword.delete(req_opts, :yahoo_creds)

        case request_quote_summary(ticker, cookie, crumb, clean_req_opts) do
          {:error, :unauthorized} when allow_refresh? and req_opts == [] ->
            YahooSession.invalidate()
            do_fetch_quote_summary(ticker, req_opts, false)

          {:error, _} ->
            do_fetch_crumb_free(ticker, clean_req_opts)

          {:ok, data} ->
            {:ok, data}
        end

      {:error, _} ->
        do_fetch_crumb_free(ticker, Keyword.delete(req_opts, :yahoo_creds))
    end
  end

  defp request_quote_summary(ticker, cookie, crumb, req_opts) do
    Enum.reduce_while(@yahoo_hosts, {:error, {:unavailable, "Yahoo fundamentals network error"}}, fn host, _acc ->
      url =
        "https://#{host}/v10/finance/quoteSummary/#{URI.encode_www_form(ticker)}?modules=#{@modules}&crumb=#{URI.encode_www_form(crumb)}"

      case Req.get(
             [
               url: url,
               headers: [
                 {"user-agent", YahooSession.user_agent()},
                 {"cookie", cookie},
                 {"accept", "application/json"}
               ],
               receive_timeout: 12_000,
               decode_body: false,
               retry: false
             ] ++ req_opts
           ) do
        {:ok, %{status: 200, body: body}} when is_binary(body) ->
          {:halt, parse_quote_summary(body, ticker)}

        {:ok, %{status: status}} when status in [401, 403] ->
          {:halt, {:error, :unauthorized}}

        {:ok, %{status: 404}} ->
          {:halt, {:error, {:not_found, "Fundamentals not found for #{ticker}"}}}

        {:ok, %{status: 429}} ->
          {:cont, {:error, {:rate_limited, "Yahoo fundamentals rate limited (HTTP 429)"}}}

        {:ok, %{status: status}} ->
          {:cont, {:error, {:unavailable, "Yahoo fundamentals HTTP #{status}"}}}

        {:error, _} ->
          {:cont, {:error, {:unavailable, "Yahoo fundamentals network error"}}}
      end
    end)
  end

  @doc """
  Pure parser for Yahoo Finance `/v10/finance/quoteSummary` JSON payloads.
  """
  def parse_quote_summary(raw, ticker) when is_binary(raw) do
    with {:ok, %{"quoteSummary" => %{"result" => [res | _]}}} <- Jason.decode(raw) do
      asset_profile = Map.get(res, "assetProfile") || %{}
      summary_detail = Map.get(res, "summaryDetail") || %{}
      key_stats = Map.get(res, "defaultKeyStatistics") || %{}
      fin_data = Map.get(res, "financialData") || %{}
      calendar = Map.get(res, "calendarEvents") || %{}
      earnings_hist = Map.get(res, "earningsHistory") || %{}
      price_mod = Map.get(res, "price") || %{}

      raw_curr =
        Map.get(price_mod, "currency") ||
          Map.get(summary_detail, "currency") ||
          Map.get(fin_data, "financialCurrency")

      {currency, price_scale} = YahooChart.normalize_currency(raw_curr)

      company_name =
        Map.get(price_mod, "longName") ||
          Map.get(price_mod, "shortName") ||
          ticker

      next_earnings_date = extract_next_earnings_date(calendar)
      ex_dividend_date = extract_date(summary_detail["exDividendDate"] || calendar["exDividendDate"])

      earnings_quarters =
        (Map.get(earnings_hist, "history") || [])
        |> Enum.map(fn item ->
          %{
            quarter: extract_date(item["quarter"]) || item["period"],
            period: item["period"],
            eps_actual: raw_num(item["epsActual"]),
            eps_estimate: raw_num(item["epsEstimate"]),
            eps_difference: raw_num(item["epsDifference"]),
            surprise_pct: pct_value(raw_num(item["surprisePercent"]))
          }
        end)

      {:ok,
       %{
         ticker: String.upcase(ticker),
         currency: currency || "USD",
         source: "yahoo_quote_summary",
         profile: %{
           company_name: company_name,
           exchange: Map.get(price_mod, "exchangeName"),
           sector: Map.get(asset_profile, "sector"),
           industry: Map.get(asset_profile, "industry"),
           country: Map.get(asset_profile, "country"),
           city: Map.get(asset_profile, "city"),
           website: Map.get(asset_profile, "website"),
           employees: raw_int(asset_profile["fullTimeEmployees"]),
           business_summary: Map.get(asset_profile, "longBusinessSummary")
         },
         valuation: %{
           market_cap: raw_num(summary_detail["marketCap"]) || raw_num(price_mod["marketCap"]),
           enterprise_value: raw_num(key_stats["enterpriseValue"]),
           trailing_pe: raw_num(summary_detail["trailingPE"]),
           forward_pe: raw_num(summary_detail["forwardPE"]) || raw_num(key_stats["forwardPE"]),
           peg_ratio: raw_num(key_stats["pegRatio"]),
           price_to_book: raw_num(key_stats["priceToBook"]),
           price_to_sales: raw_num(summary_detail["priceToSalesTrailing12Months"]),
           ev_to_ebitda: raw_num(key_stats["enterpriseToEbitda"]),
           ev_to_revenue: raw_num(key_stats["enterpriseToRevenue"]),
           beta: raw_num(summary_detail["beta"]) || raw_num(key_stats["beta"]),
           fifty_two_week_high: scale_num(raw_num(summary_detail["fiftyTwoWeekHigh"]), price_scale),
           fifty_two_week_low: scale_num(raw_num(summary_detail["fiftyTwoWeekLow"]), price_scale),
           dividend_yield: pct_value(raw_num(summary_detail["dividendYield"])),
           payout_ratio: pct_value(raw_num(summary_detail["payoutRatio"])),
           short_pct_of_float: pct_value(raw_num(key_stats["shortPercentOfFloat"])),
           shares_outstanding: raw_num(key_stats["sharesOutstanding"])
         },
         financials: %{
           current_price: scale_num(raw_num(fin_data["currentPrice"]) || raw_num(price_mod["regularMarketPrice"]), price_scale),
           revenue_growth: pct_value(raw_num(fin_data["revenueGrowth"])),
           earnings_growth: pct_value(raw_num(fin_data["earningsGrowth"])),
           gross_margins: pct_value(raw_num(fin_data["grossMargins"])),
           operating_margins: pct_value(raw_num(fin_data["operatingMargins"])),
           ebitda_margins: pct_value(raw_num(fin_data["ebitdaMargins"])),
           profit_margins: pct_value(raw_num(fin_data["profitMargins"])),
           return_on_equity: pct_value(raw_num(fin_data["returnOnEquity"])),
           return_on_assets: pct_value(raw_num(fin_data["returnOnAssets"])),
           free_cashflow: raw_num(fin_data["freeCashflow"]),
           operating_cashflow: raw_num(fin_data["operatingCashflow"]),
           total_revenue: raw_num(fin_data["totalRevenue"]),
           total_cash: raw_num(fin_data["totalCash"]),
           total_debt: raw_num(fin_data["totalDebt"]),
           debt_to_equity: raw_num(fin_data["debtToEquity"]),
           current_ratio: raw_num(fin_data["currentRatio"]),
           quick_ratio: raw_num(fin_data["quickRatio"])
         },
         analyst: %{
           target_mean: scale_num(raw_num(fin_data["targetMeanPrice"]), price_scale),
           target_low: scale_num(raw_num(fin_data["targetLowPrice"]), price_scale),
           target_high: scale_num(raw_num(fin_data["targetHighPrice"]), price_scale),
           target_median: scale_num(raw_num(fin_data["targetMedianPrice"]), price_scale),
           recommendation_key: Map.get(fin_data, "recommendationKey"),
           recommendation_mean: raw_num(fin_data["recommendationMean"]),
           analyst_count: raw_int(fin_data["numberOfAnalystOpinions"])
         },
         earnings: %{
           next_earnings_date: next_earnings_date,
           ex_dividend_date: ex_dividend_date,
           history: earnings_quarters
         },
         annual_history: []
       }}
    else
      _ -> {:error, {:not_found, "No quoteSummary data for #{ticker}"}}
    end
  end

  defp raw_num(%{"raw" => v}) when is_number(v), do: v * 1.0
  defp raw_num(v) when is_number(v), do: v * 1.0
  defp raw_num(_), do: nil

  defp raw_int(%{"raw" => v}) when is_integer(v), do: v
  defp raw_int(%{"raw" => v}) when is_float(v), do: round(v)
  defp raw_int(v) when is_integer(v), do: v
  defp raw_int(_), do: nil

  defp scale_num(nil, _), do: nil
  defp scale_num(n, scale), do: Float.round(n * scale, 4)

  defp pct_value(nil), do: nil
  defp pct_value(n), do: Float.round(n * 100.0, 2)

  defp extract_next_earnings_date(%{"earnings" => %{"earningsDate" => [first | _]}}) do
    extract_date(first)
  end

  defp extract_next_earnings_date(_), do: nil

  defp extract_date(%{"fmt" => fmt}) when is_binary(fmt) and fmt != "", do: fmt

  defp extract_date(%{"raw" => ts}) when is_integer(ts) and ts > 0 do
    case DateTime.from_unix(ts) do
      {:ok, dt} -> dt |> DateTime.to_date() |> Date.to_iso8601()
      _ -> nil
    end
  end

  defp extract_date(_), do: nil
end
