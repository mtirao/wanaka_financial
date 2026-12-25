defmodule EquityDashboard.MarketData.CompanyNews do
  @moduledoc """
  Aggregates recent company and stock news from Yahoo Finance search news
  and Google News RSS (providing broad international press coverage for
  European/LatAm/global tickers), deduplicating and sorting newest first.
  """

  alias EquityDashboard.MarketData.Cache

  @yahoo_hosts ["query1.finance.yahoo.com", "query2.finance.yahoo.com"]
  @user_agent "WanakaEquityIntelligence/1.0"
  @ttl_ms 15 * 60_000
  @max_items 15

  @doc """
  Fetches recent news articles for `ticker` (optionally enriched with `company_name`
  for better Google News RSS matching).
  """
  def fetch(ticker, company_name \\ nil, opts \\ []) when is_binary(ticker) do
    clean_ticker = ticker |> String.trim() |> String.upcase()
    req_opts = Keyword.get(opts, :req_options, [])
    cache_key = {:company_news, clean_ticker}

    fetcher = fn ->
      yahoo_items =
        case fetch_yahoo_news(clean_ticker, req_opts) do
          {:ok, list} -> list
          _ -> []
        end

      rss_items =
        if length(yahoo_items) < 8 or Keyword.get(opts, :include_rss, false) do
          query = build_rss_query(clean_ticker, company_name)

          case fetch_google_rss(query, req_opts) do
            {:ok, list} -> list
            _ -> []
          end
        else
          []
        end

      merged =
        (yahoo_items ++ rss_items)
        |> deduplicate_items()
        |> Enum.sort_by(&(&1.published_unix || 0), :desc)
        |> Enum.take(@max_items)

      {:ok, merged}
    end

    if req_opts != [] do
      fetcher.()
    else
      Cache.fetch(cache_key, @ttl_ms, fetcher, opts)
    end
  end

  defp fetch_yahoo_news(ticker, req_opts) do
    Enum.reduce_while(@yahoo_hosts, {:error, :unavailable}, fn host, _acc ->
      url =
        "https://#{host}/v1/finance/search?q=#{URI.encode_www_form(ticker)}&quotesCount=1&newsCount=12"

      case Req.get(
             [
               url: url,
               headers: [{"user-agent", @user_agent}, {"accept", "application/json"}],
               receive_timeout: 10_000,
               decode_body: false,
               retry: false
             ] ++ req_opts
           ) do
        {:ok, %{status: 200, body: body}} when is_binary(body) ->
          {:halt, parse_yahoo_news(body)}

        {:ok, %{status: 429}} ->
          {:cont, {:error, :rate_limited}}

        _ ->
          {:cont, {:error, :unavailable}}
      end
    end)
  end

  defp fetch_google_rss(query, req_opts) do
    url =
      "https://news.google.com/rss/search?q=#{URI.encode_www_form(query)}&hl=en-US&gl=US&ceid=US:en"

    case Req.get(
           [
             url: url,
             headers: [{"user-agent", @user_agent}, {"accept", "application/rss+xml, application/xml, text/xml"}],
             receive_timeout: 10_000,
             decode_body: false,
             retry: false
           ] ++ req_opts
         ) do
      {:ok, %{status: 200, body: body}} when is_binary(body) ->
        {:ok, parse_google_rss(body)}

      _ ->
        {:error, :unavailable}
    end
  end

  defp build_rss_query(ticker, nil), do: "#{ticker} stock"
  defp build_rss_query(ticker, ""), do: "#{ticker} stock"

  defp build_rss_query(ticker, company_name) do
    clean_name =
      company_name
      |> String.replace(~r/\b(Inc\.?|Corp\.?|Corporation|Ltd\.?|PLC|S\.A\.?|N\.V\.?|AG|SE)\b/i, "")
      |> String.trim()

    if clean_name == "" or String.upcase(clean_name) == ticker do
      "#{ticker} stock"
    else
      "\"#{clean_name}\" OR #{ticker} stock"
    end
  end

  # ------------------------------------------------------------------ Pure Parsers

  @doc """
  Pure parser for Yahoo Finance `/v1/finance/search` JSON news items.
  """
  def parse_yahoo_news(raw) when is_binary(raw) do
    case Jason.decode(raw) do
      {:ok, %{"news" => items}} when is_list(items) ->
        parsed =
          Enum.flat_map(items, fn item ->
            title = item["title"]
            link = item["link"]

            if is_binary(title) and title != "" and is_binary(link) do
              unix = item["providerPublishTime"]

              published_at =
                if is_integer(unix) and unix > 0 do
                  case DateTime.from_unix(unix) do
                    {:ok, dt} -> DateTime.to_iso8601(dt)
                    _ -> nil
                  end
                end

              [
                %{
                  title: String.trim(title),
                  publisher: item["publisher"] || "Yahoo Finance",
                  link: link,
                  published_at: published_at,
                  published_unix: if(is_integer(unix), do: unix, else: 0),
                  related_tickers: item["relatedTickers"] || [],
                  source: "yahoo"
                }
              ]
            else
              []
            end
          end)

        {:ok, parsed}

      _ ->
        {:ok, []}
    end
  end

  @doc """
  Pure parser for Google News RSS XML feeds.
  """
  def parse_google_rss(xml) when is_binary(xml) do
    Regex.scan(~r/<item>(.*?)<\/item>/s, xml)
    |> Enum.flat_map(fn [_, block] ->
      raw_title = extract_tag(block, "title")
      link = extract_tag(block, "link")
      pub_date = extract_tag(block, "pubDate")
      source_tag = extract_tag(block, "source")

      if is_binary(raw_title) and raw_title != "" and is_binary(link) and link != "" do
        {clean_title, fallback_publisher} = split_rss_title(raw_title)
        publisher = if is_binary(source_tag) and source_tag != "", do: source_tag, else: fallback_publisher
        {iso, unix} = parse_rfc2822_date(pub_date)

        [
          %{
            title: clean_title,
            publisher: publisher || "Google News",
            link: link,
            published_at: iso,
            published_unix: unix,
            related_tickers: [],
            source: "google_news"
          }
        ]
      else
        []
      end
    end)
  end

  defp extract_tag(block, tag) do
    case Regex.run(~r/<#{tag}(?:\s[^>]*)?>(.*?)<\/#{tag}>/s, block) do
      [_, inner] ->
        inner
        |> strip_cdata()
        |> decode_xml_entities()
        |> String.trim()

      _ ->
        nil
    end
  end

  defp strip_cdata(str) do
    str
    |> String.replace(~r/^\s*<!\[CDATA\[/, "")
    |> String.replace(~r/\]\]>\s*$/, "")
  end

  defp decode_xml_entities(str) do
    str
    |> String.replace("&amp;", "&")
    |> String.replace("&lt;", "<")
    |> String.replace("&gt;", ">")
    |> String.replace("&quot;", "\"")
    |> String.replace("&#39;", "'")
    |> String.replace("&apos;", "'")
  end

  defp split_rss_title(title) do
    case String.split(title, " - ") do
      parts when length(parts) >= 2 ->
        publisher = List.last(parts)
        headline = parts |> Enum.drop(-1) |> Enum.join(" - ")
        {String.trim(headline), String.trim(publisher)}

      _ ->
        {title, nil}
    end
  end

  @months %{
    "Jan" => 1,
    "Feb" => 2,
    "Mar" => 3,
    "Apr" => 4,
    "May" => 5,
    "Jun" => 6,
    "Jul" => 7,
    "Aug" => 8,
    "Sep" => 9,
    "Oct" => 10,
    "Nov" => 11,
    "Dec" => 12
  }

  defp parse_rfc2822_date(nil), do: {nil, 0}

  defp parse_rfc2822_date(str) when is_binary(str) do
    regex = ~r/(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})\s+(\d{2}):(\d{2}):(\d{2})/

    case Regex.run(regex, str) do
      [_, d, mon, y, h, m, s] ->
        with {day, ""} <- Integer.parse(d),
             month when is_integer(month) <- Map.get(@months, mon),
             {year, ""} <- Integer.parse(y),
             {hour, ""} <- Integer.parse(h),
             {min, ""} <- Integer.parse(m),
             {sec, ""} <- Integer.parse(s),
             {:ok, ndt} <- NaiveDateTime.new(year, month, day, hour, min, sec),
             {:ok, dt} <- DateTime.from_naive(ndt, "Etc/UTC") do
          {DateTime.to_iso8601(dt), DateTime.to_unix(dt)}
        else
          _ -> {nil, 0}
        end

      _ ->
        {nil, 0}
    end
  end

  defp deduplicate_items(items) do
    {unique, _seen} =
      Enum.reduce(items, {[], MapSet.new()}, fn item, {acc, seen} ->
        norm =
          item.title
          |> String.downcase()
          |> String.replace(~r/[^a-z0-9]+/, " ")
          |> String.trim()
          |> String.slice(0, 64)

        if MapSet.member?(seen, norm) do
          {acc, seen}
        else
          {[item | acc], MapSet.put(seen, norm)}
        end
      end)

    Enum.reverse(unique)
  end
end
