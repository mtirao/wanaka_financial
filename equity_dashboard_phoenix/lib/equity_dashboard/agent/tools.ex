defmodule EquityDashboard.Agent.Tools do
  @moduledoc """
  Tool definitions (JSON Schema) and safe Elixir executors for the agentic
  equity & company research loop. Compatible with both Anthropic `tool_use`
  and Google Gemini `functionDeclarations`.
  """

  alias EquityDashboard.{InvestorProfiles, MarketData, Portfolio, Preferences, Watchlist}

  @tool_names [
    "get_technical_analysis",
    "get_company_fundamentals",
    "get_company_news",
    "get_sec_filings",
    "get_earnings_and_events",
    "get_user_portfolio_context"
  ]

  def tool_names, do: @tool_names

  @doc """
  Canonical tool definitions shared across Anthropic and Gemini adapters.
  """
  def definitions do
    [
      %{
        name: "get_technical_analysis",
        description:
          "Fetches OHLCV price action, moving averages (SMA 20/50/200), Bollinger Bands, Wilder RSI(14), MACD(12,26,9), ATR(14), volume spike detection, automated support/resistance levels, and a composite rule-based technical score (-7 to +7) for a stock ticker.",
        parameters: %{
          type: "object",
          properties: %{
            ticker: %{type: "string", description: "Stock ticker symbol, e.g. AAPL, NVDA, SAN.MC"},
            timeframe: %{
              type: "string",
              description: "Chart window: 1mo, 3mo, 6mo, 1y, 2y, or 5y. Defaults to 1y."
            }
          },
          required: ["ticker"]
        }
      },
      %{
        name: "get_company_fundamentals",
        description:
          "Fetches company-level profile (sector, industry, exchange, business overview), valuation multiples (market cap, EV, P/E, P/B, P/S, EV/EBITDA), profitability & margins (gross/operating/profit margins, ROE, ROA), growth rates, free cash flow, balance sheet (cash, debt, debt/equity, current ratio), and multi-year financial history.",
        parameters: %{
          type: "object",
          properties: %{
            ticker: %{type: "string", description: "Stock ticker symbol"}
          },
          required: ["ticker"]
        }
      },
      %{
        name: "get_company_news",
        description:
          "Fetches recent company news headlines, publishers, dates, and article URLs from Yahoo Finance and Google News RSS to identify catalysts, sentiment, legal/regulatory events, and competitive developments.",
        parameters: %{
          type: "object",
          properties: %{
            ticker: %{type: "string", description: "Stock ticker symbol"},
            company_name: %{
              type: "string",
              description: "Optional company name for broader international press coverage"
            }
          },
          required: ["ticker"]
        }
      },
      %{
        name: "get_sec_filings",
        description:
          "Fetches official SEC EDGAR filings (10-K, 10-Q, 8-K, 20-F, 6-K with direct document URLs) and multi-year audited GAAP annual & quarterly financials (Revenue, Net Income, Operating Cash Flow, Diluted EPS, Stockholders Equity, Long-Term Debt). Gracefully notes if the company is a non-US issuer.",
        parameters: %{
          type: "object",
          properties: %{
            ticker: %{type: "string", description: "Stock ticker symbol"}
          },
          required: ["ticker"]
        }
      },
      %{
        name: "get_earnings_and_events",
        description:
          "Fetches upcoming earnings/dividend calendar events, recent quarterly EPS beat/miss history, and recent quarterly revenue/earnings trends from filings and market data.",
        parameters: %{
          type: "object",
          properties: %{
            ticker: %{type: "string", description: "Stock ticker symbol"}
          },
          required: ["ticker"]
        }
      },
      %{
        name: "get_user_portfolio_context",
        description:
          "Fetches the user's personal Wanaka portfolio context for this ticker: whether they already own it, shares held, average cost basis, unrealized/realized P&L, position weight %, total equity allocation % vs their Investor Profile target equity %, risk tier, investment horizon, max acceptable loss %, ESG preference, and watchlist price targets.",
        parameters: %{
          type: "object",
          properties: %{
            ticker: %{type: "string", description: "Stock ticker symbol"}
          },
          required: ["ticker"]
        }
      }
    ]
  end

  def anthropic_tools(opts \\ []) do
    custom =
      Enum.map(definitions(), fn d ->
        %{
          name: d.name,
          description: d.description,
          input_schema: d.parameters
        }
      end)

    if Keyword.get(opts, :enable_web_search, true) do
      custom ++ [%{type: "web_search_20250305", name: "web_search", max_uses: 3}]
    else
      custom
    end
  end

  def gemini_function_declarations do
    Enum.map(definitions(), fn d ->
      %{
        name: d.name,
        description: d.description,
        parameters: d.parameters
      }
    end)
  end

  @doc """
  Human-readable live status label for a tool execution step.
  """
  def step_label(name, args \\ %{}) do
    ticker = (args["ticker"] || args[:ticker] || "") |> to_string() |> String.upcase()
    suffix = if ticker != "", do: " for #{ticker}", else: ""

    case name do
      "get_technical_analysis" -> "Computing technical indicators & support/resistance#{suffix}"
      "get_company_fundamentals" -> "Analyzing company fundamentals, valuation & balance sheet#{suffix}"
      "get_company_news" -> "Scanning recent company news & press coverage#{suffix}"
      "get_sec_filings" -> "Checking SEC EDGAR 10-K/10-Q filings & GAAP financials#{suffix}"
      "get_earnings_and_events" -> "Reviewing earnings history & upcoming catalysts#{suffix}"
      "get_user_portfolio_context" -> "Evaluating fit with your portfolio & Investor Profile#{suffix}"
      "web_search" -> "Searching the live web for breaking company news & competitive context"
      other -> "Running #{other}#{suffix}"
    end
  end

  @doc """
  Executes a named tool safely and returns `{:ok, result_map}` (always JSON-encodable).
  Supports a custom `:tool_executor` callback in `ctx` for deterministic testing.
  """
  def execute(name, args, ctx) when is_binary(name) and is_map(args) and is_map(ctx) do
    case Map.get(ctx, :tool_executor) do
      fun when is_function(fun, 3) ->
        fun.(name, args, ctx)

      _ ->
        do_execute(name, args, ctx)
    end
  end

  defp do_execute("get_technical_analysis", args, ctx) do
    ticker = pick_ticker(args, ctx)
    timeframe = args["timeframe"] || "1y"
    md_opts = Map.get(ctx, :market_data_opts, [])

    case MarketData.get_technical_analysis(ticker, timeframe, md_opts) do
      {:ok, %{chart: chart, technicals: tech}} ->
        recent_bars =
          chart.bars
          |> Enum.take(-10)
          |> Enum.map(fn b ->
            %{date: b.time, open: b.open, high: b.high, low: b.low, close: b.close, volume: b.volume}
          end)

        {:ok,
         %{
           ticker: chart.ticker,
           company_name: chart.company_name,
           exchange: chart.exchange,
           currency: chart.currency,
           timeframe: chart.timeframe,
           current_price: chart.regular_market_price,
           previous_close: chart.previous_close,
           day_change: chart.day_change,
           day_change_pct: chart.day_change_pct,
           fifty_two_week_high: chart.fifty_two_week_high,
           fifty_two_week_low: chart.fifty_two_week_low,
           technical_signal: tech.signal,
           technical_score: tech.score,
           reasons: tech.reasons,
           indicators: tech.latest,
           support_levels: tech.support_levels,
           resistance_levels: tech.resistance_levels,
           recent_10_bars: recent_bars
         }}

      {:error, {_kind, msg}} ->
        {:ok, %{error: msg, ticker: ticker}}

      {:error, reason} ->
        {:ok, %{error: inspect(reason), ticker: ticker}}
    end
  end

  defp do_execute("get_company_fundamentals", args, ctx) do
    ticker = pick_ticker(args, ctx)
    md_opts = Map.get(ctx, :market_data_opts, [])

    case MarketData.get_fundamentals(ticker, md_opts) do
      {:ok, data} -> {:ok, data}
      {:error, {_kind, msg}} -> {:ok, %{error: msg, ticker: ticker}}
      {:error, reason} -> {:ok, %{error: inspect(reason), ticker: ticker}}
    end
  end

  defp do_execute("get_company_news", args, ctx) do
    ticker = pick_ticker(args, ctx)
    company_name = args["company_name"] || Map.get(ctx, :company_name)
    md_opts = Map.get(ctx, :market_data_opts, [])

    case MarketData.get_company_news(ticker, company_name, md_opts) do
      {:ok, items} ->
        compact =
          items
          |> Enum.take(12)
          |> Enum.map(fn item ->
            %{
              title: item.title,
              publisher: item.publisher,
              published_at: item.published_at,
              url: item.link,
              source: item.source
            }
          end)

        {:ok, %{ticker: ticker, article_count: length(compact), articles: compact}}

      {:error, reason} ->
        {:ok, %{ticker: ticker, article_count: 0, articles: [], error: inspect(reason)}}
    end
  end

  defp do_execute("get_sec_filings", args, ctx) do
    ticker = pick_ticker(args, ctx)
    md_opts = Map.get(ctx, :market_data_opts, [])

    case MarketData.get_sec_filings(ticker, md_opts) do
      {:ok, data} ->
        {:ok,
         %{
           available: data.available,
           ticker: data.ticker,
           reason: Map.get(data, :reason),
           cik: data.cik,
           entity_name: data.entity_name,
           recent_filings: Enum.take(data.filings, 10),
           annual_gaap_financials: data.annual_financials,
           quarterly_gaap_financials: Enum.take(data.quarterly_financials, 6)
         }}

      {:error, {_kind, msg}} ->
        {:ok, %{available: false, ticker: ticker, error: msg}}

      {:error, reason} ->
        {:ok, %{available: false, ticker: ticker, error: inspect(reason)}}
    end
  end

  defp do_execute("get_earnings_and_events", args, ctx) do
    ticker = pick_ticker(args, ctx)
    md_opts = Map.get(ctx, :market_data_opts, [])

    fundamentals =
      case MarketData.get_fundamentals(ticker, md_opts) do
        {:ok, f} -> f
        _ -> nil
      end

    sec =
      case MarketData.get_sec_filings(ticker, md_opts) do
        {:ok, s} -> s
        _ -> nil
      end

    recent_material_filings =
      if sec && sec.available do
        sec.filings
        |> Enum.filter(&(&1.form in ["10-Q", "10-K", "8-K", "6-K", "20-F"]))
        |> Enum.take(6)
      else
        []
      end

    {:ok,
     %{
       ticker: ticker,
       next_earnings_date: fundamentals && get_in(fundamentals, [:earnings, :next_earnings_date]),
       ex_dividend_date: fundamentals && get_in(fundamentals, [:earnings, :ex_dividend_date]),
       eps_surprise_history: (fundamentals && get_in(fundamentals, [:earnings, :history])) || [],
       quarterly_gaap_trend: if(sec && sec.available, do: Enum.take(sec.quarterly_financials, 6), else: []),
       recent_material_filings: recent_material_filings
     }}
  end

  defp do_execute("get_user_portfolio_context", args, ctx) do
    ticker = pick_ticker(args, ctx)
    user_id = ctx.user_id

    summary = Portfolio.portfolio_summary(user_id)
    position = Enum.find(summary.positions, &(&1.ticker == ticker))
    trades = Portfolio.list_trades(user_id, ticker: ticker, limit: 10)
    profile = InvestorProfiles.get_profile(user_id)
    prefs = Preferences.get_preferences(user_id)
    watchlist_item = Watchlist.get_by_ticker(user_id, ticker)

    {:ok,
     %{
       ticker: ticker,
       base_currency: prefs.base_currency,
       owned: position != nil,
       position:
         if position do
           %{
             shares: position.quantity,
             unit_price: position.unit_price,
             currency: position.currency,
             position_value_native: position.position_value,
             position_value_base: position.position_base,
             weight_pct_of_equities: position.weight_pct,
             avg_cost: position.avg_cost,
             unrealized_pnl: position.unrealized_pnl,
             unrealized_pnl_pct: position.unrealized_pnl_pct,
             realized_pnl: position.realized_pnl
           }
         else
           nil
         end,
       recent_trades:
         Enum.map(trades, fn t ->
           %{
             side: t.side,
             quantity: Decimal.to_float(t.quantity),
             price: Decimal.to_float(t.price),
             currency: t.currency,
             executed_at: Date.to_iso8601(t.executed_at),
             thesis_note: t.thesis_note
           }
         end),
       watchlist:
         if watchlist_item do
           %{
             target_buy_price: watchlist_item.target_buy_price && Decimal.to_float(watchlist_item.target_buy_price),
             target_sell_price: watchlist_item.target_sell_price && Decimal.to_float(watchlist_item.target_sell_price),
             notes: watchlist_item.notes
           }
         else
           nil
         end,
       portfolio_allocation: %{
         total_equity_base: summary.total_equity_base,
         total_assets_base: summary.total_assets_base,
         actual_equity_pct: summary.actual_equity_pct,
         target_equity_pct: summary.target_equity_pct,
         allocation_gap_pct: summary.allocation_gap_pct,
         holdings_count: summary.holding_count
       },
       investor_profile:
         if profile do
           %{
             risk_tier: profile.risk_tier,
             risk_score: profile.risk_score,
             time_horizon_years: profile.time_horizon_years,
             emergency_fund_months: profile.emergency_fund_months,
             experience_level: profile.experience_level,
             max_acceptable_loss_pct: profile.max_acceptable_loss_pct,
             market_drop_reaction: profile.market_drop_reaction,
             esg_preference: profile.esg_preference,
             target_equities_pct: profile.equities_pct,
             target_fixed_income_pct: profile.fixed_income_pct,
             target_cash_pct: profile.cash_pct
           }
         else
           nil
         end
     }}
  end

  defp do_execute(unknown, _args, _ctx) do
    {:ok, %{error: "Unknown tool: #{unknown}"}}
  end

  defp pick_ticker(args, ctx) do
    raw = args["ticker"] || args[:ticker] || Map.get(ctx, :ticker, "")
    raw |> to_string() |> String.trim() |> String.upcase()
  end
end
