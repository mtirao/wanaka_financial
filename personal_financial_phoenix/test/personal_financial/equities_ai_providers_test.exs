defmodule PersonalFinancial.EquitiesAiProvidersTest do
  use PersonalFinancialWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias PersonalFinancial.Equities.{Gemini, Service}
  alias PersonalFinancial.Preferences

  setup do
    orig = Application.get_env(:personal_financial, :equity)
    bars = for i <- 1..60, do: %{close: 100.0 + i * 0.5, volume: 1_500_000.0}

    Application.put_env(:personal_financial, :equity,
      period: "6mo",
      interval: "1d",
      cache_ttl_seconds: 60,
      stale_cache_ttl_seconds: 60,
      max_concurrency: 2,
      ai_enabled: true,
      ai_provider: :anthropic,
      ai_model: "claude-sonnet-5-5",
      gemini_model: "gemini-4-hydrogen",
      antigravity_agent: "antigravity-preview-09-2026",
      antigravity_model: "gemini-4-hydrogen",
      fetch_fn: fn _ticker, _, _ -> {:ok, bars} end,
      ai_fn: fn provider, model, ev ->
        {:ok, "Narrative from #{provider}:#{model} for #{ev.ticker}"}
      end
    )

    Service.clear_cache()

    on_exit(fn ->
      Application.put_env(:personal_financial, :equity, orig)
      Service.clear_cache()
    end)

    :ok
  end

  describe "Gemini.parse_interaction_response/2" do
    test "extracts trailing model_output text after thought and tool steps" do
      payload =
        Jason.encode!(%{
          "status" => "completed",
          "steps" => [
            %{"type" => "thought", "signature" => "sig1", "summary" => "Analyzing RSI"},
            %{"type" => "google_search_call", "name" => "google_search"},
            %{"type" => "google_search_result", "result" => "ok"},
            %{
              "type" => "model_output",
              "content" => [
                %{"type" => "text", "text" => "AAPL shows steady upward momentum."}
              ]
            }
          ]
        })

      assert {:ok, "AAPL shows steady upward momentum."} = Gemini.parse_interaction_response(payload)
    end

    test "returns error message when interaction status is failed" do
      payload =
        Jason.encode!(%{
          "status" => "failed",
          "error" => %{"message" => "quota exceeded"}
        })

      assert {:error, msg} = Gemini.parse_interaction_response(payload, "Antigravity")
      assert msg =~ "Antigravity: quota exceeded"
    end

    test "extract_error_detail/1 parses Google API JSON error messages (e.g. HTTP 402)" do
      body =
        Jason.encode!(%{
          "error" => %{
            "code" => "payment_required",
            "message" => "Your prepayment credits are depleted."
          }
        })

      assert Gemini.extract_error_detail(body) == "Your prepayment credits are depleted."
      assert Gemini.extract_error_detail("not json") == nil
    end
  end

  describe "per-user AI provider routing & cache isolation" do
    test "routes each user to their preferred AI engine and isolates cache by provider and model" do
      {user, _} = create_user_fixture()

      # Default -> Anthropic
      {:ok, [dto1]} = Service.analyze_tickers_for_user(user.id, true, ["AAPL"])
      assert dto1.aiSummary == "Narrative from anthropic:claude-sonnet-5-5 for AAPL"

      # Switch user preference to Gemini API with gemini-4-neon -> immediate switch (no stale Anthropic cache)
      {:ok, _} = Preferences.patch_preferences(user.id, %{"equityAiProvider" => "gemini", "equityAiModel" => "gemini-4-neon"})
      {:ok, [dto2]} = Service.analyze_tickers_for_user(user.id, true, ["AAPL"])
      assert dto2.aiSummary == "Narrative from gemini:gemini-4-neon for AAPL"

      # Switch user preference to Antigravity Agent -> uses antigravity + default gemini-4-hydrogen
      {:ok, _} = Preferences.patch_preferences(user.id, %{"equityAiProvider" => "antigravity", "equityAiModel" => nil})
      {:ok, [dto3]} = Service.analyze_tickers_for_user(user.id, true, ["AAPL"])
      assert dto3.aiSummary == "Narrative from antigravity:gemini-4-hydrogen for AAPL"
    end
  end

  describe "ProfileLive AI provider picker" do
    test "user can select Gemini API and Antigravity Agent in /profile and persist to preferences", %{conn: conn} do
      {user, _} = create_user_fixture()
      {token, _} = create_session_fixture(user)

      {:ok, view, html} = live(with_session_cookie(conn, token), "/profile")
      assert html =~ "Equity AI narrative engine"
      assert html =~ "Anthropic (Claude)"
      assert html =~ "Google Gemini API"
      assert html =~ "Antigravity Agent"

      # Switch to Gemini API
      view
      |> form("#profile-ai-form", %{"equity_ai_provider" => "gemini", "equity_ai_model" => ""})
      |> render_change()

      assert Preferences.get_preferences(user.id).equityAiProvider == "gemini"
      assert Preferences.get_preferences(user.id).equityAiModel == nil

      # Pick specific Gemini model
      view
      |> form("#profile-ai-form", %{"equity_ai_provider" => "gemini", "equity_ai_model" => "gemini-4-neon"})
      |> render_change()

      assert Preferences.get_preferences(user.id).equityAiModel == "gemini-4-neon"

      # Switch to Antigravity Agent -> resets model override to server default
      view
      |> form("#profile-ai-form", %{"equity_ai_provider" => "antigravity", "equity_ai_model" => "gemini-4-neon"})
      |> render_change()

      prefs = Preferences.get_preferences(user.id)
      assert prefs.equityAiProvider == "antigravity"
      assert prefs.equityAiModel == nil
    end
  end

  describe "InvestorProfileLive async equity analysis with loading state" do
    test "shows loading spinner state and then renders analyzed ticker with user's AI engine", %{conn: conn} do
      {user, _} = create_user_fixture()
      {token, _} = create_session_fixture(user)
      {:ok, _} = Preferences.patch_preferences(user.id, %{"equityAiProvider" => "gemini", "equityAiModel" => "gemini-4-neon"})

      {:ok, view, _html} = live(with_session_cookie(conn, token), "/investor-profile?tab=equities")

      # Submit triggers immediate loading state then async message populates results
      loading_html =
        view
        |> form("form[phx-submit='analyze_ticker']", %{"ticker" => "AAPL", "ai" => "true"})
        |> render_submit()

      assert loading_html =~ "Analyzing…"
      assert loading_html =~ "Gemini API (gemini-4-neon)"

      # Render after async handle_info completes
      done_html = render(view)
      assert done_html =~ "AAPL"
      assert done_html =~ "Narrative from gemini:gemini-4-neon for AAPL"
      refute done_html =~ "Analyzing…"
    end
  end
end
