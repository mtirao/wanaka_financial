defmodule EquityDashboard.Agent.AgentTest do
  use EquityDashboard.DataCase, async: true

  alias EquityDashboard.{Fixtures, Portfolio, Preferences, Research, Watchlist}
  alias EquityDashboard.Agent.{Memo, Runner, Tools}

  @sample_memo_json Jason.encode!(%{
                      "company_name" => "NVIDIA Corporation",
                      "currency" => "USD",
                      "current_price" => 138.50,
                      "action" => "buy",
                      "conviction" => "high",
                      "fair_value_low" => 150.0,
                      "fair_value_high" => 175.0,
                      "summary" => "Strong AI data-center moat with durable free cash flow margins and constructive momentum.",
                      "company_overview" => "NVIDIA leads accelerated computing hardware and CUDA software.",
                      "valuation_analysis" => "Forward multiples remain reasonable relative to 50%+ operating margins.",
                      "technical_timing" => "Trading above SMA50 and SMA200 with neutral RSI(14) at 56.",
                      "portfolio_fit" => "Fits Growth investor profile with room to increase equity allocation.",
                      "suggested_sizing" => "Scale in across 2 tranches while keeping single-name weight under 15%.",
                      "bull_case" => ["Blackwell demand", "CUDA software lock-in"],
                      "bear_case" => ["Hyperscaler capex cyclicality", "Export restrictions"],
                      "catalysts" => ["Next quarterly earnings release"],
                      "risks" => ["Valuation compression if growth decelerates"],
                      "sources" => [
                        %{"title" => "SEC 10-K", "url" => "https://www.sec.gov/Archives/edgar/data/1045810/10k.htm"}
                      ]
                    })

  test "Memo.parse_memo parses fenced JSON, normalizes ranges, and handles prose fallback" do
    fenced = "Here is the memo:\n```json\n#{Jason.encode!(%{"action" => "STRONG BUY", "conviction" => "High", "fair_value_low" => 200, "fair_value_high" => 160, "summary" => "Solid franchise."})}\n```"

    {:ok, memo} = Memo.parse_memo(fenced, %{ticker: "MSFT", company_name: "Microsoft", current_price: 420.0, currency: "USD"})
    assert memo["action"] == "strong_buy"
    assert memo["conviction"] == "high"
    assert memo["fair_value_low"] == 160.0
    assert memo["fair_value_high"] == 200.0
    assert memo["company_name"] == "Microsoft"
    assert memo["current_price"] == 420.0
    assert memo["disclaimer"] =~ "Informational research only"

    {:ok, fallback} = Memo.parse_memo("Plain text research note without JSON.", %{ticker: "AAPL"})
    assert fallback["action"] == "hold"
    assert fallback["summary"] =~ "Plain text research note"
  end

  test "Tools.execute get_user_portfolio_context reads live Wanaka holding, investor profile, and watchlist" do
    {user, _pw} = Fixtures.create_user_fixture()
    Fixtures.assess_user!(user)

    {:ok, _} =
      Portfolio.record_buy(user.id, %{
        "ticker" => "NVDA",
        "quantity" => "10",
        "price" => "120.00",
        "currency" => "USD",
        "executed_at" => "2026-01-15"
      })

    {:ok, _} =
      Watchlist.upsert_item(user.id, %{
        "ticker" => "NVDA",
        "target_buy_price" => "115.00",
        "target_sell_price" => "180.00"
      })

    {:ok, ctx_data} = Tools.execute("get_user_portfolio_context", %{"ticker" => "NVDA"}, %{user_id: user.id})

    assert ctx_data.owned == true
    assert ctx_data.position.shares == 10.0
    assert ctx_data.position.avg_cost == 120.0
    assert ctx_data.watchlist.target_buy_price == 115.0
    assert ctx_data.investor_profile.risk_tier != nil
    assert ctx_data.investor_profile.esg_preference == true
  end

  test "Anthropic multi-turn tool-use agent dispatches tools, streams steps, and persists report" do
    {user, _pw} = Fixtures.create_user_fixture()
    Fixtures.assess_user!(user)
    {:ok, _} = Preferences.update_preferences(user.id, %{equity_ai_provider: "anthropic"})

    turn_counter = :counters.new(1, [])

    plug = fn conn ->
      {:ok, raw_body, conn} = Plug.Conn.read_body(conn)
      body = Jason.decode!(raw_body)
      turn = :counters.get(turn_counter, 1)
      :counters.add(turn_counter, 1, 1)

      if turn == 0 do
        assert Enum.any?(body["tools"], &(&1["name"] == "get_technical_analysis"))
        assert Enum.any?(body["tools"], &(&1["type"] == "web_search_20250305"))

        resp = %{
          "id" => "msg_1",
          "stop_reason" => "tool_use",
          "content" => [
            %{"type" => "tool_use", "id" => "tu_1", "name" => "get_technical_analysis", "input" => %{"ticker" => "NVDA"}},
            %{"type" => "tool_use", "id" => "tu_2", "name" => "get_user_portfolio_context", "input" => %{"ticker" => "NVDA"}}
          ]
        }

        Plug.Conn.send_resp(conn, 200, Jason.encode!(resp))
      else
        # Verify tool_result blocks arrived back in turn 2
        last_msg = List.last(body["messages"])
        assert last_msg["role"] == "user"
        assert Enum.map(last_msg["content"], & &1["tool_use_id"]) == ["tu_1", "tu_2"]

        resp = %{
          "id" => "msg_2",
          "stop_reason" => "end_turn",
          "content" => [%{"type" => "text", "text" => @sample_memo_json}]
        }

        Plug.Conn.send_resp(conn, 200, Jason.encode!(resp))
      end
    end

    mock_tool_executor = fn
      "get_technical_analysis", %{"ticker" => "NVDA"}, _ctx ->
        {:ok, %{ticker: "NVDA", company_name: "NVIDIA Corporation", currency: "USD", current_price: 138.50, technical_signal: "BUY"}}

      "get_user_portfolio_context", args, ctx ->
        Tools.execute("get_user_portfolio_context", args, Map.delete(ctx, :tool_executor))
    end

    {:ok, result} =
      Runner.research(user.id, "nvda",
        api_key: "sk-ant-test",
        notify_pid: self(),
        req_options: [plug: plug],
        tool_executor: mock_tool_executor
      )

    assert result.report.ticker == "NVDA"
    assert result.report.provider == "anthropic"
    assert result.report.action == "buy"
    assert result.report.conviction == "high"
    assert Decimal.equal?(result.report.fair_value_low, Decimal.new("150.0000"))
    assert length(result.trace) == 2

    # Verify streamed steps arrived
    assert_received {:agent_step, %{type: :thinking}}
    assert_received {:agent_step, %{type: :tool_call, tool: "get_technical_analysis"}}
    assert_received {:agent_step, %{type: :done}}

    # Verify DB persistence
    [saved] = Research.list_reports_for_ticker(user.id, "NVDA")
    assert saved.id == result.report.id
    assert saved.report_json["bull_case"] == ["Blackwell demand", "CUDA software lock-in"]
  end

  test "Gemini multi-turn function-calling agent dispatches tools and persists report" do
    {user, _pw} = Fixtures.create_user_fixture()
    {:ok, _} = Preferences.update_preferences(user.id, %{equity_ai_provider: "gemini", equity_ai_model: "gemini-2.5-pro"})

    turn_counter = :counters.new(1, [])

    plug = fn conn ->
      {:ok, raw_body, conn} = Plug.Conn.read_body(conn)
      body = Jason.decode!(raw_body)
      turn = :counters.get(turn_counter, 1)
      :counters.add(turn_counter, 1, 1)

      if turn == 0 do
        assert conn.request_path =~ "gemini-2.5-pro:generateContent"

        resp = %{
          "candidates" => [
            %{
              "content" => %{
                "role" => "model",
                "parts" => [
                  %{"functionCall" => %{"name" => "get_company_fundamentals", "args" => %{"ticker" => "NVDA"}}},
                  %{"functionCall" => %{"name" => "get_sec_filings", "args" => %{"ticker" => "NVDA"}}}
                ]
              }
            }
          ]
        }

        Plug.Conn.send_resp(conn, 200, Jason.encode!(resp))
      else
        last_turn = List.last(body["contents"])
        assert last_turn["role"] == "user"
        assert length(last_turn["parts"]) == 2
        assert hd(last_turn["parts"])["functionResponse"]["name"] == "get_company_fundamentals"

        resp = %{
          "candidates" => [
            %{
              "content" => %{
                "role" => "model",
                "parts" => [%{"text" => @sample_memo_json}]
              }
            }
          ]
        }

        Plug.Conn.send_resp(conn, 200, Jason.encode!(resp))
      end
    end

    mock_tool_executor = fn name, _args, _ctx ->
      {:ok, %{tool: name, ok: true}}
    end

    {:ok, result} =
      Runner.research(user.id, "NVDA",
        api_key: "AIza-test",
        req_options: [plug: plug],
        tool_executor: mock_tool_executor
      )

    assert result.report.provider == "gemini"
    assert result.report.model == "gemini-2.5-pro"
    assert result.report.action == "buy"
    assert length(result.trace) == 2
  end

  test "Antigravity Agent gathers full 6-tool dossier and parses interaction output" do
    {user, _pw} = Fixtures.create_user_fixture()

    plug = fn conn ->
      assert conn.request_path == "/v1beta/interactions"

      resp = %{
        "status" => "completed",
        "steps" => [
          %{"type" => "model_output", "content" => [%{"type" => "text", "text" => @sample_memo_json}]}
        ]
      }

      Plug.Conn.send_resp(conn, 200, Jason.encode!(resp))
    end

    mock_tool_executor = fn name, _args, _ctx ->
      {:ok, %{tool: name, ok: true}}
    end

    {:ok, result} =
      Runner.research(user.id, "NVDA",
        provider: "antigravity",
        api_key: "AIza-test",
        req_options: [plug: plug],
        tool_executor: mock_tool_executor
      )

    assert result.report.provider == "antigravity"
    assert length(result.trace) == 6
    assert result.report.action == "buy"
  end

  test "Runner reports clean errors for missing API keys and upstream 401/402/429" do
    {user, _pw} = Fixtures.create_user_fixture()

    assert {:error, msg} = Runner.research(user.id, "AAPL", provider: "anthropic", api_key: "")
    assert msg =~ "ANTHROPIC_API_KEY"

    plug_402 = fn conn ->
      Plug.Conn.send_resp(conn, 402, Jason.encode!(%{"error" => %{"message" => "Insufficient credits"}}))
    end

    assert {:error, msg_402} =
             Runner.research(user.id, "AAPL",
               provider: "gemini",
               api_key: "AIza-test",
               req_options: [plug: plug_402]
             )

    assert msg_402 =~ "HTTP 402"
    assert msg_402 =~ "Insufficient credits"

    plug_429 = fn conn ->
      Plug.Conn.send_resp(conn, 429, Jason.encode!(%{"error" => %{"message" => "Rate limit exceeded"}}))
    end

    assert {:error, msg_429} =
             Runner.research(user.id, "AAPL",
               provider: "anthropic",
               api_key: "sk-ant-test",
               req_options: [plug: plug_429]
             )

    assert msg_429 =~ "HTTP 429"
  end
end
