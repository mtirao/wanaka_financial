defmodule PersonalFinancialWeb.EquityControllerTest do
  use PersonalFinancialWeb.ConnCase, async: false

  alias PersonalFinancial.Equities.{Indicators, MarketData, Service, Signals}
  alias PersonalFinancial.InvestorProfiles

  setup do
    orig = Application.get_env(:personal_financial, :equity, [])
    Service.clear_cache()

    on_exit(fn ->
      Application.put_env(:personal_financial, :equity, orig)
      Service.clear_cache()
    end)

    :ok
  end

  test "pure indicators & signals produce expected BUY/HOLD/SELL evaluation" do
    # 60 bars trending down sharply -> oversold RSI & lower BB
    bars =
      for i <- 1..60 do
        %{close: 200.0 - i * 1.5, volume: if(i == 60, do: 5_000_000.0, else: 1_000_000.0)}
      end

    ind = Indicators.compute(Indicators.default_config(), "AAPL", bars)
    assert ind.close == 110.0
    assert ind.rsi < 30.0
    assert ind.volume_spike == true
    assert ind.sma50 != nil
    assert ind.sma200 == nil

    ev = Signals.compute(Signals.default_config(), ind)
    assert ev.signal in ["BUY", "HOLD", "SELL"]
    assert ev.reasons != []
  end

  test "parse_yahoo_chart parses valid v8 chart payload" do
    payload =
      Jason.encode!(%{
        "chart" => %{
          "result" => [
            %{
              "indicators" => %{
                "quote" => [
                  %{
                    "close" => [100.5, nil, 102.0],
                    "volume" => [1000, 500, 1200]
                  }
                ]
              }
            }
          ]
        }
      })

    assert {:ok, [%{close: 100.5, volume: 1000.0}, %{close: 102.0, volume: 1200.0}]} =
             MarketData.parse_yahoo_chart(payload)
  end

  test "GET /api/equities/analyze/:ticker and /batch/default handle validation, empty holdings, and stubbed bars", %{conn: conn} do
    {user, _} = create_user_fixture()
    {token, _} = create_session_fixture(user)

    # Invalid ticker -> 400 INVALID_TICKER
    resp_bad = conn |> with_session_cookie(token) |> get("/api/equities/analyze/BAD%20TICKER!")
    assert json_response(resp_bad, 400)["errorCode"] == "INVALID_TICKER"

    # Batch default with no equity holdings -> 404 NO_EQUITY_HOLDINGS
    resp_empty = build_conn() |> with_session_cookie(token) |> get("/api/equities/analyze/batch/default")
    assert json_response(resp_empty, 404)["errorCode"] == "NO_EQUITY_HOLDINGS"

    # Inject deterministic fetch_fn (no external network calls)
    bars = for i <- 1..60, do: %{close: 100.0 + i * 0.5, volume: 1_000_000.0}

    Application.put_env(:personal_financial, :equity,
      period: "6mo",
      interval: "1d",
      cache_ttl_seconds: 60,
      stale_cache_ttl_seconds: 60,
      max_concurrency: 2,
      ai_enabled: true,
      anthropic_api_key: nil,
      fetch_fn: fn
        "UNKNOWN", _, _ -> {:error, :not_found}
        _ticker, _, _ -> {:ok, bars}
      end
    )

    # Single ticker analysis with ai=true (missing key -> graceful aiNote)
    insight = build_conn() |> with_session_cookie(token) |> get("/api/equities/analyze/aapl?ai=true") |> json_response(200)
    assert insight["ticker"] == "AAPL"
    assert insight["signal"] in ["BUY", "HOLD", "SELL"]
    assert insight["aiSummary"] == nil
    assert insight["aiNote"] =~ "ANTHROPIC_API_KEY"
    assert insight["indicators"]["close"] == 130.0

    # Unknown ticker -> 404 EQUITY_DATA_NOT_FOUND
    resp_nf = build_conn() |> with_session_cookie(token) |> get("/api/equities/analyze/UNKNOWN")
    assert json_response(resp_nf, 404)["errorCode"] == "EQUITY_DATA_NOT_FOUND"

    # Add an equity holding and run batch default
    {:ok, _} = InvestorProfiles.assess(user.id, valid_assessment_payload())

    build_conn()
    |> with_session_cookie(token)
    |> put_json_headers()
    |> post("/api/assets", %{
      "kind" => "asset",
      "name" => "msft",
      "category" => "equity",
      "currency" => "USD",
      "value" => 400,
      "valuedAt" => Date.to_iso8601(Date.utc_today())
    })
    |> json_response(201)

    batch = build_conn() |> with_session_cookie(token) |> get("/api/equities/analyze/batch/default") |> json_response(200)
    assert length(batch) == 1
    assert hd(batch)["ticker"] == "MSFT"
  end
end
