defmodule PersonalFinancial.Equities.MarketData do
  @moduledoc """
  Market-data HTTP provider chain (Yahoo Finance v8 chart query1/query2,
  Twelve Data, EODHD) with typed error classification (not_found vs rate_limited
  vs transient), matching `MarketDataProvider.hs` and `YahooFinanceClient.hs`.
  """

  @yahoo_hosts ["query1.finance.yahoo.com", "query2.finance.yahoo.com"]
  # Yahoo Finance's edge WAF rejects spoofed browser User-Agents whose TLS
  # fingerprint does not match Chrome/Firefox with immediate HTTP 429; an
  # honest client identifier succeeds cleanly from both residential and cloud IPs.
  @yahoo_ua "WanakaPersonalFinancial/1.0"

  def parse_provider_order(raw) when is_binary(raw) do
    trimmed = raw |> String.trim() |> String.downcase()

    if trimmed in ["", "auto"] do
      [:yahoo, :twelvedata, :eodhd]
    else
      trimmed
      |> String.split(",", trim: true)
      |> Enum.map(&String.trim/1)
      |> Enum.flat_map(fn
        "yahoo" -> [:yahoo]
        "twelvedata" -> [:twelvedata]
        "eodhd" -> [:eodhd]
        _ -> []
      end)
      |> Enum.uniq()
      |> case do
        [] -> [:yahoo]
        list -> list
      end
    end
  end

  def parse_provider_order(_), do: [:yahoo, :twelvedata, :eodhd]

  def fetch_bars(provider, ticker, period, interval, cfg) do
    case provider do
      :yahoo -> fetch_yahoo_bars(ticker, period, interval)
      :twelvedata -> fetch_twelvedata_bars(ticker, interval, cfg.twelvedata_api_key)
      :eodhd -> fetch_eodhd_bars(ticker, cfg.eodhd_api_key)
    end
  end

  @doc """
  Fetches the latest closing quote (`%{price, currency, as_of}`) for `ticker`
  using the configured provider chain (defaulting to Yahoo Finance `range=5d&interval=1d`).
  """
  def fetch_latest_quote(ticker, cfg, today \\ Date.utc_today()) do
    providers = Map.get(cfg, :providers, [:yahoo, :twelvedata, :eodhd])

    Enum.reduce_while(providers, {:error, :not_found, nil, "not found"}, fn provider, acc ->
      res =
        case provider do
          :yahoo ->
            fetch_yahoo_latest_quote(ticker, today)

          other ->
            case fetch_bars(other, ticker, "1mo", "1d", cfg) do
              {:ok, bars} when bars != [] ->
                {:ok, %{price: List.last(bars).close, currency: nil, as_of: today}}

              err ->
                err
            end
        end

      case res do
        {:ok, quote_map} -> {:halt, {:ok, quote_map}}
        {:error, :skipped, _, _} -> {:cont, acc}
        {:error, :not_found, _, _} -> {:cont, acc}
        {:error, kind, retry, reason} -> {:cont, {:error, kind, retry, reason}}
      end
    end)
  end

  # ------------------------------------------------------------------ Yahoo Finance

  def fetch_yahoo_latest_quote(ticker, today \\ Date.utc_today()) do
    Enum.reduce_while(@yahoo_hosts, {:error, :unavailable, nil, "yahoo network error"}, fn host, _acc ->
      url =
        "https://#{host}/v8/finance/chart/#{URI.encode_www_form(ticker)}?range=5d&interval=1d"

      case Req.get(url,
             headers: [{"user-agent", @yahoo_ua}, {"accept", "application/json"}],
             receive_timeout: 10_000,
             decode_body: false,
             retry: false
           ) do
        {:ok, %{status: 200, body: body}} when is_binary(body) ->
          case parse_yahoo_latest_quote(body, today) do
            {:ok, quote_map} -> {:halt, {:ok, quote_map}}
            _ -> {:halt, {:error, :not_found, nil, "No quote returned for #{ticker}"}}
          end

        {:ok, %{status: 404}} ->
          {:halt, {:error, :not_found, nil, "Ticker not found"}}

        {:ok, %{status: 429, headers: headers}} ->
          retry_after = parse_retry_after(headers)
          {:cont, {:error, :rate_limited, retry_after, "yahoo HTTP 429"}}

        {:ok, %{status: status}} ->
          {:cont, {:error, :unavailable, nil, "yahoo HTTP #{status}"}}

        {:error, _} ->
          {:cont, {:error, :unavailable, nil, "yahoo network error"}}
      end
    end)
  end

  def parse_yahoo_latest_quote(raw, today \\ Date.utc_today()) when is_binary(raw) do
    with {:ok, %{"chart" => %{"result" => [first | _]}}} <- Jason.decode(raw) do
      meta = Map.get(first, "meta") || %{}
      {currency, scale} = normalize_yahoo_currency(Map.get(meta, "currency"))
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

      raw_closes = Map.get(quote_map, "close") || []

      case latest_bar_with_date(timestamps, adj_closes, raw_closes, today) do
        {price, as_of} ->
          {:ok, %{price: price * scale, currency: currency, as_of: as_of}}

        nil ->
          case Map.get(meta, "regularMarketPrice") do
            p when is_number(p) and p > 0 ->
              as_of = unix_to_clamped_date(Map.get(meta, "regularMarketTime"), today)
              {:ok, %{price: p * 1.0 * scale, currency: currency, as_of: as_of}}

            _ ->
              {:error, :invalid_payload}
          end
      end
    else
      _ -> {:error, :invalid_payload}
    end
  end

  defp latest_bar_with_date(timestamps, adj_closes, raw_closes, today) do
    n = Enum.max([length(timestamps), length(adj_closes), length(raw_closes), 0])

    if n == 0 do
      nil
    else
      0..(n - 1)
      |> Enum.reverse()
      |> Enum.find_value(fn idx ->
        a = Enum.at(adj_closes, idx)
        c = Enum.at(raw_closes, idx)
        ts = Enum.at(timestamps, idx)

        picked =
          cond do
            is_number(a) and a > 0 -> a * 1.0
            is_number(c) and c > 0 -> c * 1.0
            true -> nil
          end

        if picked do
          {picked, unix_to_clamped_date(ts, today)}
        end
      end)
    end
  end

  defp unix_to_clamped_date(ts, today) when is_integer(ts) and ts > 0 do
    case DateTime.from_unix(ts) do
      {:ok, dt} ->
        day = DateTime.to_date(dt)
        if Date.compare(day, today) == :gt, do: today, else: day

      _ ->
        today
    end
  end

  defp unix_to_clamped_date(_ts, today), do: today

  defp normalize_yahoo_currency("GBp"), do: {"GBP", 0.01}
  defp normalize_yahoo_currency("GBX"), do: {"GBP", 0.01}
  defp normalize_yahoo_currency("ILa"), do: {"ILS", 0.01}
  defp normalize_yahoo_currency("ILA"), do: {"ILS", 0.01}
  defp normalize_yahoo_currency("ZAc"), do: {"ZAR", 0.01}
  defp normalize_yahoo_currency("ZAC"), do: {"ZAR", 0.01}

  defp normalize_yahoo_currency(curr) when is_binary(curr) do
    up = curr |> String.trim() |> String.upcase()
    if Regex.match?(~r/^[A-Z]{3}$/, up), do: {up, 1.0}, else: {nil, 1.0}
  end

  defp normalize_yahoo_currency(_), do: {nil, 1.0}

  def fetch_yahoo_bars(ticker, period, interval) do
    Enum.reduce_while(@yahoo_hosts, {:error, :unavailable, nil, "yahoo network error"}, fn host, _acc ->
      url =
        "https://#{host}/v8/finance/chart/#{URI.encode_www_form(ticker)}?range=#{URI.encode_www_form(period)}&interval=#{URI.encode_www_form(interval)}"

      case Req.get(url,
             headers: [{"user-agent", @yahoo_ua}, {"accept", "application/json"}],
             receive_timeout: 10_000,
             decode_body: false,
             retry: false
           ) do
        {:ok, %{status: 200, body: body}} when is_binary(body) ->
          case parse_yahoo_chart(body) do
            {:ok, bars} when bars != [] -> {:halt, {:ok, bars}}
            _ -> {:halt, {:error, :not_found, nil, "No bars returned for #{ticker}"}}
          end

        {:ok, %{status: 404}} ->
          {:halt, {:error, :not_found, nil, "Ticker not found"}}

        {:ok, %{status: 429, headers: headers}} ->
          retry_after = parse_retry_after(headers)
          {:cont, {:error, :rate_limited, retry_after, "yahoo HTTP 429"}}

        {:ok, %{status: status}} ->
          {:cont, {:error, :unavailable, nil, "yahoo HTTP #{status}"}}

        {:error, _} ->
          {:cont, {:error, :unavailable, nil, "yahoo network error"}}
      end
    end)
  end

  def parse_yahoo_chart(raw) when is_binary(raw) do
    with {:ok, %{"chart" => %{"result" => [first | _]}}} <- Jason.decode(raw),
         %{"indicators" => indicators} <- first do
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

      raw_closes = Map.get(quote_map, "close") || []
      raw_volumes = Map.get(quote_map, "volume") || []

      n = max(length(raw_closes), length(adj_closes))
      bars = extract_yahoo_bars(n, adj_closes, raw_closes, raw_volumes)

      {:ok, bars}
    else
      _ -> {:error, :invalid_payload}
    end
  end

  defp extract_yahoo_bars(0, _adjs, _closes, _vols), do: []

  defp extract_yahoo_bars(k, adjs, closes, vols) do
    {a, adjs_rest} = pop_list(adjs)
    {c, closes_rest} = pop_list(closes)
    {v, vols_rest} = pop_list(vols)

    picked_close =
      cond do
        is_number(a) and a > 0 -> a * 1.0
        is_number(c) and c > 0 -> c * 1.0
        true -> nil
      end

    picked_vol = if is_number(v) and v >= 0, do: v * 1.0, else: 0.0

    rest = extract_yahoo_bars(k - 1, adjs_rest, closes_rest, vols_rest)

    case picked_close do
      nil -> rest
      px -> [%{close: px, volume: picked_vol} | rest]
    end
  end

  defp pop_list([h | t]), do: {h, t}
  defp pop_list([]), do: {nil, []}

  # ------------------------------------------------------------------ Twelve Data

  defp fetch_twelvedata_bars(_ticker, _interval, nil), do: {:error, :skipped, nil, "no API key"}
  defp fetch_twelvedata_bars(_ticker, _interval, ""), do: {:error, :skipped, nil, "no API key"}

  defp fetch_twelvedata_bars(ticker, interval, api_key) do
    td_interval = if(interval == "1wk", do: "1week", else: "1day")

    url =
      "https://api.twelvedata.com/time_series?symbol=#{URI.encode_www_form(ticker)}&interval=#{td_interval}&outputsize=260&apikey=#{URI.encode_www_form(api_key)}"

    case Req.get(url, receive_timeout: 10_000, decode_body: false, retry: false) do
      {:ok, %{status: 200, body: body}} when is_binary(body) ->
        case Jason.decode(body) do
          {:ok, %{"status" => "error", "code" => 429}} ->
            {:error, :rate_limited, 60, "twelvedata HTTP 429"}

          {:ok, %{"values" => values}} when is_list(values) and values != [] ->
            bars =
              values
              |> Enum.reverse()
              |> Enum.flat_map(fn row ->
                with {c, ""} <- Float.parse(to_string(row["close"] || "")),
                     true <- c > 0 do
                  vol =
                    case Float.parse(to_string(row["volume"] || "0")) do
                      {v, ""} when v >= 0 -> v
                      _ -> 0.0
                    end

                  [%{close: c, volume: vol}]
                else
                  _ -> []
                end
              end)

            if bars == [], do: {:error, :not_found, nil, "No bars"}, else: {:ok, bars}

          _ ->
            {:error, :not_found, nil, "No data"}
        end

      {:ok, %{status: 429, headers: headers}} ->
        {:error, :rate_limited, parse_retry_after(headers), "twelvedata HTTP 429"}

      {:ok, %{status: status}} ->
        {:error, :unavailable, nil, "twelvedata HTTP #{status}"}

      {:error, _} ->
        {:error, :unavailable, nil, "twelvedata network error"}
    end
  end

  # ------------------------------------------------------------------ EODHD

  defp fetch_eodhd_bars(_ticker, nil), do: {:error, :skipped, nil, "no API key"}
  defp fetch_eodhd_bars(_ticker, ""), do: {:error, :skipped, nil, "no API key"}

  defp fetch_eodhd_bars(ticker, api_key) do
    sym = if String.contains?(ticker, "."), do: ticker, else: "#{ticker}.US"
    from_date = Date.add(Date.utc_today(), -220) |> Date.to_iso8601()
    url = "https://eodhd.com/api/eod/#{URI.encode_www_form(sym)}?from=#{from_date}&fmt=json&api_token=#{URI.encode_www_form(api_key)}"

    case Req.get(url, receive_timeout: 10_000, decode_body: false, retry: false) do
      {:ok, %{status: 200, body: body}} when is_binary(body) ->
        case Jason.decode(body) do
          {:ok, rows} when is_list(rows) and rows != [] ->
            bars =
              Enum.flat_map(rows, fn
                %{"close" => c} = row when is_number(c) and c > 0 ->
                  v = Map.get(row, "volume", 0)
                  [%{close: c * 1.0, volume: if(is_number(v) and v >= 0, do: v * 1.0, else: 0.0)}]

                _ ->
                  []
              end)

            if bars == [], do: {:error, :not_found, nil, "No bars"}, else: {:ok, bars}

          _ ->
            {:error, :not_found, nil, "No data"}
        end

      {:ok, %{status: 404}} ->
        {:error, :not_found, nil, "Not found"}

      {:ok, %{status: 429, headers: headers}} ->
        {:error, :rate_limited, parse_retry_after(headers), "eodhd HTTP 429"}

      {:ok, %{status: status}} ->
        {:error, :unavailable, nil, "eodhd HTTP #{status}"}

      {:error, _} ->
        {:error, :unavailable, nil, "eodhd network error"}
    end
  end

  defp parse_retry_after(headers) do
    headers
    |> Enum.find_value(fn
      {k, [v | _]} -> if String.downcase(to_string(k)) == "retry-after", do: v
      {k, v} -> if String.downcase(to_string(k)) == "retry-after", do: v
    end)
    |> case do
      v when is_binary(v) ->
        case Integer.parse(String.trim(v)) do
          {n, ""} when n > 0 -> n
          _ -> nil
        end

      _ ->
        nil
    end
  end
end
