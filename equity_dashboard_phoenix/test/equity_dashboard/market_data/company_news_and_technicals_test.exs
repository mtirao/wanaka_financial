defmodule EquityDashboard.MarketData.CompanyNewsAndTechnicalsTest do
  use EquityDashboard.DataCase, async: true

  alias EquityDashboard.{Fixtures, MarketData, Portfolio}
  alias EquityDashboard.MarketData.{CompanyNews, Technicals}

  test "CompanyNews merges Yahoo and Google RSS feeds and deduplicates headlines" do
    yahoo_json =
      Jason.encode!(%{
        "news" => [
          %{
            "title" => "Banco Santander reports record Q4 net profit",
            "publisher" => "Reuters",
            "link" => "https://finance.yahoo.com/news/san-q4",
            "providerPublishTime" => 1_736_000_000,
            "relatedTickers" => ["SAN.MC"]
          }
        ]
      })

    rss_xml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <rss version="2.0"><channel>
      <item>
        <title><![CDATA[Banco Santander reports record Q4 net profit - Reuters]]></title>
        <link>https://news.google.com/articles/dup</link>
        <pubDate>Sat, 04 Jan 2025 14:13:20 GMT</pubDate>
        <source url="https://reuters.com">Reuters</source>
      </item>
      <item>
        <title>Santander expands digital banking &amp; buyback plan - Bloomberg</title>
        <link>https://news.google.com/articles/buyback</link>
        <pubDate>Sun, 05 Jan 2025 10:00:00 GMT</pubDate>
        <source url="https://bloomberg.com">Bloomberg</source>
      </item>
    </channel></rss>
    """

    plug = fn conn ->
      if conn.host == "news.google.com" do
        Plug.Conn.send_resp(conn, 200, rss_xml)
      else
        Plug.Conn.send_resp(conn, 200, yahoo_json)
      end
    end

    {:ok, items} = CompanyNews.fetch("SAN.MC", "Banco Santander, S.A.", req_options: [plug: plug])
    assert length(items) == 2
    assert hd(items).title == "Santander expands digital banking & buyback plan"
    assert hd(items).publisher == "Bloomberg"
    assert hd(items).source == "google_news"
    assert List.last(items).source == "yahoo"
  end

  test "Technicals computes full time-series arrays, support/resistance, and composite score" do
    # 250 daily bars with an uptrend and subtle oscillations so pivots & SMA200 populate
    start_ts = 1_704_067_200

    bars =
      for i <- 0..249 do
        ts = start_ts + i * 86_400
        {:ok, dt} = DateTime.from_unix(ts)
        wave = :math.sin(i / 6.0) * 4.0
        base = 100.0 + i * 0.25 + wave
        open = Float.round(base - 0.5, 2)
        close = Float.round(base + 0.5, 2)
        high = Float.round(max(open, close) + 1.5, 2)
        low = Float.round(min(open, close) - 1.5, 2)
        vol = if i == 249, do: 5_000_000.0, else: 1_500_000.0

        %{
          time: dt |> DateTime.to_date() |> Date.to_iso8601(),
          timestamp: ts,
          open: open,
          high: high,
          low: low,
          close: close,
          adjclose: close,
          volume: vol
        }
      end

    analysis = Technicals.analyze("NVDA", bars)

    assert analysis.ticker == "NVDA"
    assert analysis.bar_count == 250
    assert analysis.score >= -7 and analysis.score <= 7
    assert analysis.signal in ["STRONG_BUY", "BUY", "HOLD", "SELL", "STRONG_SELL"]
    assert is_number(analysis.latest.sma20)
    assert is_number(analysis.latest.sma50)
    assert is_number(analysis.latest.sma200)
    assert analysis.latest.sma50 > analysis.latest.sma200
    assert is_number(analysis.latest.rsi14)
    assert is_number(analysis.latest.macd_histogram)
    assert is_number(analysis.latest.atr14)
    assert analysis.latest.volume_spike == true

    # Full series populated with expected lengths
    assert length(analysis.series.sma20) == 231
    assert length(analysis.series.sma50) == 201
    assert length(analysis.series.sma200) == 51
    assert length(analysis.series.rsi14) == 236
    assert length(analysis.series.macd_histogram) == 217
    assert length(analysis.series.atr14) == 237

    # Trimming keeps warm SMA200 values on a 30-day window
    cutoff = start_ts + 220 * 86_400
    trimmed = Technicals.trim_series(analysis, cutoff)
    assert length(trimmed.series.sma200) == 30
    assert Map.keys(hd(trimmed.series.sma200)) |> Enum.sort() == [:time, :value]
  end

  test "MarketData.get_technical_analysis warms up SMA200 and trims to requested window" do
    start_ts = 1_672_531_200
    timestamps = for i <- 0..249, do: start_ts + i * 86_400
    closes = for i <- 0..249, do: Float.round(150.0 + i * 0.2, 2)
    opens = Enum.map(closes, &(&1 - 0.5))
    highs = Enum.map(closes, &(&1 + 1.0))
    lows = Enum.map(closes, &(&1 - 1.0))
    vols = List.duplicate(2_000_000, 250)

    payload =
      Jason.encode!(%{
        "chart" => %{
          "result" => [
            %{
              "meta" => %{"symbol" => "AAPL", "currency" => "USD", "regularMarketPrice" => List.last(closes)},
              "timestamp" => timestamps,
              "indicators" => %{
                "quote" => [%{"open" => opens, "high" => highs, "low" => lows, "close" => closes, "volume" => vols}]
              }
            }
          ]
        }
      })

    plug = fn conn -> Plug.Conn.send_resp(conn, 200, payload) end

    {:ok, %{chart: chart, technicals: tech}} =
      MarketData.get_technical_analysis("AAPL", "1mo", req_options: [plug: plug])

    assert chart.timeframe == "1mo"
    # 31-day window over daily bars => ~32 bars displayed while SMA200 is still warm!
    assert length(chart.bars) <= 35
    assert is_number(tech.latest.sma200)
    assert length(tech.series.sma200) == length(chart.bars)
  end

  test "MarketData.sync_holding_quote respects Investor Profile gate and writes valuation" do
    {unassessed_user, _pw} = Fixtures.create_user_fixture()

    assert {:error, {:investor_profile_required, _}} =
             MarketData.sync_holding_quote(unassessed_user.id, Ecto.UUID.generate())

    {user, _pw} = Fixtures.create_user_fixture()
    Fixtures.assess_user!(user)

    {:ok, %{asset: asset}} =
      Portfolio.record_buy(user.id, %{
        "ticker" => "AAPL",
        "quantity" => "5",
        "price" => "200.00",
        "currency" => "USD",
        "executed_at" => "2026-01-10"
      })

    # 2026-01-12T00:00:00Z
    quote_ts = DateTime.to_unix(~U[2026-01-12 16:00:00Z])

    quote_json =
      Jason.encode!(%{
        "chart" => %{
          "result" => [
            %{
              "meta" => %{"symbol" => "AAPL", "currency" => "USD", "regularMarketPrice" => 242.75},
              "timestamp" => [quote_ts],
              "indicators" => %{
                "quote" => [%{"open" => [240.0], "high" => [243.0], "low" => [239.0], "close" => [242.75], "volume" => [1_000_000]}]
              }
            }
          ]
        }
      })

    plug = fn conn -> Plug.Conn.send_resp(conn, 200, quote_json) end

    {:ok, %{valuation: val, quote: q}} =
      MarketData.sync_holding_quote(user.id, asset.id, req_options: [plug: plug], today: ~D[2026-01-15])

    assert q.price == 242.75
    assert Decimal.equal?(val.value, Decimal.new("242.75"))
    assert val.valued_at == ~D[2026-01-12]

    [pos] = Portfolio.list_equity_positions(user.id)
    assert pos.unit_price == 242.75
    assert pos.position_value == 1213.75
  end
end
