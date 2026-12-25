defmodule EquityDashboard.MarketData.YahooChart do
  @moduledoc """
  Yahoo Finance v8 OHLCV chart, live quote, and global ticker search client.
  Uses ETS caching, query1/query2 host fallback, honest User-Agent (avoiding edge WAF 429s),
  and sub-unit currency normalization (GBp/GBX, ILa, ZAc).
  """

  alias EquityDashboard.MarketData.Cache

  @yahoo_hosts ["query1.finance.yahoo.com", "query2.finance.yahoo.com"]
  @yahoo_ua "WanakaEquityIntelligence/1.0"

  @timeframes %{
    "5d" => %{range: "5d", interval: "15m", ttl_ms: 5 * 60_000, intraday: true},
    "1mo" => %{range: "1mo", interval: "1d", ttl_ms: 15 * 60_000, intraday: false},
    "3mo" => %{range: "3mo", interval: "1d", ttl_ms: 30 * 60_000, intraday: false},
    "6mo" => %{range: "6mo", interval: "1d", ttl_ms: 30 * 60_000, intraday: false},
    "1y" => %{range: "1y", interval: "1d", ttl_ms: 30 * 60_000, intraday: false},
    "2y_daily" => %{range: "2y", interval: "1d", ttl_ms: 30 * 60_000, intraday: false},
    "2y" => %{range: "2y", interval: "1wk", ttl_ms: 60 * 60_000, intraday: false},
    "5y" => %{range: "5y", interval: "1wk", ttl_ms: 60 * 60_000, intraday: false}
  }

  def valid_timeframes, do: ["5d", "1mo", "3mo", "6mo", "1y", "2y", "5y"]

  def timeframe_spec(tf) when is_binary(tf) do
    Map.get(@timeframes, String.downcase(String.trim(tf)), @timeframes["1y"])
  end

  def timeframe_spec(_), do: @timeframes["1y"]

  @doc """
  Fetches OHLCV chart data + metadata for `ticker` and `timeframe` (`"1mo"`, `"3mo"`,
  `"6mo"`, `"1y"`, `"2y"`, `"5y"`, `"5d"`, or internal `"2y_daily"`).
  """
  def fetch_chart(ticker, timeframe \\ "1y", opts \\ []) when is_binary(ticker) do
    clean_ticker = ticker |> String.trim() |> String.upcase()
    spec = timeframe_spec(timeframe)
    req_opts = Keyword.get(opts, :req_options, [])
    cache_key = {:yahoo_chart, clean_ticker, spec.range, spec.interval}

    fetcher = fn ->
      do_fetch_chart(clean_ticker, timeframe, spec, req_opts)
    end

    if req_opts != [] do
      fetcher.()
    else
      Cache.fetch(cache_key, spec.ttl_ms, fetcher, opts)
    end
  end

  @doc """
  Fetches the latest quote (`%{ticker, price, previous_close, day_change, day_change_pct,
  currency, as_of, company_name, exchange}`) using a lightweight `5d/1d` chart call.
  """
  def fetch_quote(ticker, opts \\ []) when is_binary(ticker) do
    clean_ticker = ticker |> String.trim() |> String.upcase()
    req_opts = Keyword.get(opts, :req_options, [])
    cache_key = {:yahoo_quote, clean_ticker}
    today = Keyword.get(opts, :today, Date.utc_today())

    fetcher = fn ->
      spec = %{range: "5d", interval: "1d", intraday: false}

      case do_fetch_chart(clean_ticker, "5d", spec, req_opts) do
        {:ok, chart} ->
          latest_bar = List.last(chart.bars)

          price =
            cond do
              is_number(chart.regular_market_price) and chart.regular_market_price > 0 ->
                chart.regular_market_price

              latest_bar != nil ->
                latest_bar.close

              true ->
                nil
            end

          if is_number(price) and price > 0 do
            as_of =
              case latest_bar do
                %{timestamp: ts} when is_integer(ts) -> clamp_unix_date(ts, today)
                _ -> today
              end

            {:ok,
             %{
               ticker: clean_ticker,
               company_name: chart.company_name,
               exchange: chart.exchange,
               currency: chart.currency || "USD",
               price: Float.round(price * 1.0, 4),
               previous_close: chart.previous_close,
               day_change: chart.day_change,
               day_change_pct: chart.day_change_pct,
               as_of: as_of
             }}
          else
            {:error, {:not_found, "No quote price available for #{clean_ticker}"}}
          end

        {:error, reason} ->
          {:error, reason}
      end
    end

    if req_opts != [] do
      fetcher.()
    else
      Cache.fetch(cache_key, 5 * 60_000, fetcher, opts)
    end
  end

  @doc """
  Searches global equity/ETF tickers via Yahoo Finance search endpoint.
  """
  def search_tickers(query, opts \\ []) when is_binary(query) do
    trimmed = String.trim(query)

    if trimmed == "" do
      {:ok, []}
    else
      req_opts = Keyword.get(opts, :req_options, [])
      cache_key = {:yahoo_search, String.downcase(trimmed)}

      fetcher = fn ->
        do_search_tickers(trimmed, req_opts)
      end

      if req_opts != [] do
        fetcher.()
      else
        Cache.fetch(cache_key, 10 * 60_000, fetcher, opts)
      end
    end
  end

  # ------------------------------------------------------------------ HTTP

  defp do_fetch_chart(ticker, timeframe, spec, req_opts) do
    Enum.reduce_while(@yahoo_hosts, {:error, {:unavailable, "Yahoo Finance network error"}}, fn host, _acc ->
      url =
        "https://#{host}/v8/finance/chart/#{URI.encode_www_form(ticker)}?range=#{URI.encode_www_form(spec.range)}&interval=#{URI.encode_www_form(spec.interval)}&includePrePost=false"

      case Req.get(
             [
               url: url,
               headers: [{"user-agent", @yahoo_ua}, {"accept", "application/json"}],
               receive_timeout: 12_000,
               decode_body: false,
               retry: false
             ] ++ req_opts
           ) do
        {:ok, %{status: 200, body: body}} when is_binary(body) ->
          case parse_chart(body, ticker: ticker, timeframe: timeframe, interval: spec.interval, intraday: spec.intraday) do
            {:ok, %{bars: []}} ->
              {:halt, {:error, {:not_found, "No OHLCV bars returned for #{ticker}"}}}

            {:ok, chart} ->
              {:halt, {:ok, chart}}

            {:error, _} ->
              {:halt, {:error, {:not_found, "Invalid chart payload for #{ticker}"}}}
          end

        {:ok, %{status: 404}} ->
          {:halt, {:error, {:not_found, "Ticker #{ticker} not found"}}}

        {:ok, %{status: 429}} ->
          {:cont, {:error, {:rate_limited, "Yahoo Finance rate limited (HTTP 429)"}}}

        {:ok, %{status: status}} ->
          {:cont, {:error, {:unavailable, "Yahoo Finance HTTP #{status}"}}}

        {:error, _} ->
          {:cont, {:error, {:unavailable, "Yahoo Finance network error"}}}
      end
    end)
  end

  defp do_search_tickers(query, req_opts) do
    Enum.reduce_while(@yahoo_hosts, {:error, {:unavailable, "Yahoo Finance search error"}}, fn host, _acc ->
      url =
        "https://#{host}/v1/finance/search?q=#{URI.encode_www_form(query)}&quotesCount=10&newsCount=0&enableFuzzyQuery=false"

      case Req.get(
             [
               url: url,
               headers: [{"user-agent", @yahoo_ua}, {"accept", "application/json"}],
               receive_timeout: 8_000,
               decode_body: false,
               retry: false
             ] ++ req_opts
           ) do
        {:ok, %{status: 200, body: body}} when is_binary(body) ->
          {:halt, parse_search_quotes(body)}

        {:ok, %{status: 429}} ->
          {:cont, {:error, {:rate_limited, "Yahoo Finance search rate limited"}}}

        {:ok, %{status: status}} ->
          {:cont, {:error, {:unavailable, "Yahoo Finance search HTTP #{status}"}}}

        {:error, _} ->
          {:cont, {:error, {:unavailable, "Yahoo Finance search network error"}}}
      end
    end)
  end

  # ------------------------------------------------------------------ Pure Parsers

  @doc """
  Pure parser for Yahoo Finance `/v8/finance/chart` JSON payload.
  Produces TradingView `lightweight-charts`-ready ascending unique OHLCV bars.
  """
  def parse_chart(raw, opts \\ []) when is_binary(raw) do
    with {:ok, %{"chart" => %{"result" => [first | _]}}} <- Jason.decode(raw) do
      meta = Map.get(first, "meta") || %{}
      {currency, scale} = normalize_currency(Map.get(meta, "currency"))
      intraday = Keyword.get(opts, :intraday, false)
      interval = Keyword.get(opts, :interval, Map.get(meta, "dataGranularity") || "1d")
      timeframe = Keyword.get(opts, :timeframe, Map.get(meta, "range") || "1y")

      timestamps = Map.get(first, "timestamp") || []
      indicators = Map.get(first, "indicators") || %{}

      quote_map =
        case Map.get(indicators, "quote") do
          [q | _] when is_map(q) -> q
          _ -> %{}
        end

      adj_closes =
        case Map.get(indicators, "adjclose") do
          [%{"adjclose" => list} | _] when is_list(list) -> list
          _ -> []
        end

      opens = Map.get(quote_map, "open") || []
      highs = Map.get(quote_map, "high") || []
      lows = Map.get(quote_map, "low") || []
      closes = Map.get(quote_map, "close") || []
      volumes = Map.get(quote_map, "volume") || []

      bars =
        build_bars(timestamps, opens, highs, lows, closes, adj_closes, volumes, scale, intraday)

      reg_price = scale_num(Map.get(meta, "regularMarketPrice"), scale)

      prev_close =
        scale_num(
          Map.get(meta, "chartPreviousClose") || Map.get(meta, "previousClose"),
          scale
        )

      {day_change, day_change_pct} = compute_day_change(reg_price, prev_close, bars)

      symbol = Map.get(meta, "symbol") || Keyword.get(opts, :ticker, "")

      {:ok,
       %{
         ticker: String.upcase(to_string(Keyword.get(opts, :ticker, symbol))),
         symbol: symbol,
         company_name: Map.get(meta, "longName") || Map.get(meta, "shortName") || symbol,
         exchange: Map.get(meta, "fullExchangeName") || Map.get(meta, "exchangeName"),
         instrument_type: Map.get(meta, "instrumentType"),
         currency: currency || "USD",
         timeframe: timeframe,
         interval: interval,
         intraday: intraday,
         regular_market_price: reg_price || (if bars != [], do: List.last(bars).close, else: nil),
         previous_close: prev_close,
         day_change: day_change,
         day_change_pct: day_change_pct,
         fifty_two_week_high: scale_num(Map.get(meta, "fiftyTwoWeekHigh"), scale),
         fifty_two_week_low: scale_num(Map.get(meta, "fiftyTwoWeekLow"), scale),
         bars: bars
       }}
    else
      _ -> {:error, :invalid_payload}
    end
  end

  def parse_search_quotes(raw) when is_binary(raw) do
    case Jason.decode(raw) do
      {:ok, %{"quotes" => quotes}} when is_list(quotes) ->
        results =
          quotes
          |> Enum.filter(fn q ->
            qtype = Map.get(q, "quoteType")
            is_binary(Map.get(q, "symbol")) and qtype in ["EQUITY", "ETF", "INDEX", "MUTUALFUND", nil]
          end)
          |> Enum.map(fn q ->
            %{
              ticker: String.upcase(Map.get(q, "symbol", "")),
              name: Map.get(q, "longname") || Map.get(q, "shortname") || Map.get(q, "symbol"),
              exchange: Map.get(q, "exchDisp") || Map.get(q, "exchange"),
              type: Map.get(q, "quoteType") || "EQUITY",
              sector: Map.get(q, "sectorDisp") || Map.get(q, "sector")
            }
          end)

        {:ok, results}

      _ ->
        {:ok, []}
    end
  end

  defp build_bars(timestamps, opens, highs, lows, closes, adj_closes, volumes, scale, intraday) do
    n = length(timestamps)

    if n == 0 do
      []
    else
      0..(n - 1)
      |> Enum.reduce(%{}, fn idx, acc ->
        ts = Enum.at(timestamps, idx)
        o = Enum.at(opens, idx)
        h = Enum.at(highs, idx)
        l = Enum.at(lows, idx)
        c = Enum.at(closes, idx)
        adj = Enum.at(adj_closes, idx)
        v = Enum.at(volumes, idx)

        if is_integer(ts) and ts > 0 and is_number(c) and c > 0 do
          close_val = round4(c * scale)
          open_val = if is_number(o) and o > 0, do: round4(o * scale), else: close_val
          raw_high = if is_number(h) and h > 0, do: round4(h * scale), else: max(open_val, close_val)
          raw_low = if is_number(l) and l > 0, do: round4(l * scale), else: min(open_val, close_val)
          high_val = max(raw_high, max(open_val, close_val))
          low_val = min(raw_low, min(open_val, close_val))
          adj_val = if is_number(adj) and adj > 0, do: round4(adj * scale), else: close_val
          vol_val = if is_number(v) and v >= 0, do: v * 1.0, else: 0.0
          time_key = format_bar_time(ts, intraday)

          bar = %{
            time: time_key,
            timestamp: ts,
            open: open_val,
            high: high_val,
            low: low_val,
            close: close_val,
            adjclose: adj_val,
            volume: vol_val
          }

          Map.put(acc, time_key, bar)
        else
          acc
        end
      end)
      |> Map.values()
      |> Enum.sort_by(& &1.timestamp)
    end
  end

  defp format_bar_time(ts, true), do: ts

  defp format_bar_time(ts, false) do
    case DateTime.from_unix(ts) do
      {:ok, dt} -> dt |> DateTime.to_date() |> Date.to_iso8601()
      _ -> Integer.to_string(ts)
    end
  end

  defp compute_day_change(price, prev_close, bars) do
    cond do
      is_number(price) and length(bars) >= 2 ->
        prev = Enum.at(bars, -2).close

        if is_number(prev) and prev > 0 do
          diff = Float.round(price - prev, 4)
          pct = Float.round(diff / prev * 100.0, 2)
          {diff, pct}
        else
          {nil, nil}
        end

      is_number(price) and is_number(prev_close) and prev_close > 0 ->
        diff = Float.round(price - prev_close, 4)
        pct = Float.round(diff / prev_close * 100.0, 2)
        {diff, pct}

      true ->
        {nil, nil}
    end
  end

  @doc false
  def normalize_currency("GBp"), do: {"GBP", 0.01}
  def normalize_currency("GBX"), do: {"GBP", 0.01}
  def normalize_currency("ILa"), do: {"ILS", 0.01}
  def normalize_currency("ILA"), do: {"ILS", 0.01}
  def normalize_currency("ZAc"), do: {"ZAR", 0.01}
  def normalize_currency("ZAC"), do: {"ZAR", 0.01}

  def normalize_currency(curr) when is_binary(curr) do
    up = curr |> String.trim() |> String.upcase()
    if Regex.match?(~r/^[A-Z]{3}$/, up), do: {up, 1.0}, else: {nil, 1.0}
  end

  def normalize_currency(_), do: {nil, 1.0}

  defp scale_num(n, scale) when is_number(n), do: round4(n * scale)
  defp scale_num(_, _), do: nil

  defp round4(x), do: Float.round(x * 1.0, 4)

  defp clamp_unix_date(ts, today) do
    case DateTime.from_unix(ts) do
      {:ok, dt} ->
        day = DateTime.to_date(dt)
        if Date.compare(day, today) == :gt, do: today, else: day

      _ ->
        today
    end
  end
end
