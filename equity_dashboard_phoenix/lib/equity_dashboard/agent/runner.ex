defmodule EquityDashboard.Agent.Runner do
  @moduledoc """
  Orchestrates an agentic AI equity & company research run for a user and ticker:
  1. Resolves the user's preferred AI engine (`anthropic`, `gemini`, or `antigravity`)
     from shared Wanaka `preferences` (with optional per-run overrides).
  2. Streams live step progress events (`{:agent_step, step}`) to the calling LiveView
     or `on_step` callback.
  3. Runs the multi-turn tool-calling agent (`AnthropicAgent` or `GeminiAgent`).
  4. Validates and normalizes the structured JSON research memo (`Memo.parse_memo/2`).
  5. Persists the completed report into `equity_research_reports`.
  """

  alias EquityDashboard.{Preferences, Research}
  alias EquityDashboard.Agent.{AnthropicAgent, GeminiAgent, Memo}

  @doc """
  Executes a full agentic equity research run and persists the report.

  Options:
  - `:provider` — override user's saved provider (`"anthropic" | "gemini" | "antigravity"`)
  - `:model` — override model name
  - `:question` — optional specific investor question to emphasize
  - `:notify_pid` — PID that receives `{:agent_step, %{type, tool, label, at}}`
  - `:on_step` — callback `fn step -> :ok end`
  - `:persist` — boolean, defaults to `true`
  - `:enable_web_search` — boolean for Anthropic native web search, defaults to `true`
  - `:max_steps` — integer max agent turns, defaults to `8`
  - `:req_options` — extra `Req` options (e.g. `plug:` in tests)
  - `:tool_executor` — custom 3-arity tool executor for tests
  - `:market_data_opts` — extra options passed down to `MarketData` calls
  - `:api_key` — explicit API key override (primarily for tests)
  """
  def research(user_id, ticker, opts \\ []) when is_binary(user_id) and is_binary(ticker) do
    clean_ticker = ticker |> String.trim() |> String.upcase()

    if clean_ticker == "" do
      {:error, "Ticker is required."}
    else
      engine = resolve_engine(user_id, opts)
      on_step = build_step_callback(opts)

      ctx = %{
        user_id: user_id,
        ticker: clean_ticker,
        tool_executor: Keyword.get(opts, :tool_executor),
        market_data_opts: Keyword.get(opts, :market_data_opts, [])
      }

      agent_opts =
        opts
        |> Keyword.put(:on_step, on_step)

      with {:ok, api_key} <- fetch_api_key(engine.provider, opts),
           {:ok, %{raw_text: raw_text, trace: trace, facts: facts}} <-
             dispatch_agent(engine, api_key, clean_ticker, ctx, agent_opts),
           fallbacks <- Map.put(facts, :ticker, clean_ticker),
           {:ok, memo} <- Memo.parse_memo(raw_text, fallbacks) do
        report_json =
          memo
          |> Map.put("tool_trace", trace)
          |> Map.put("generated_at", DateTime.utc_now() |> DateTime.to_iso8601())

        if Keyword.get(opts, :persist, true) do
          {:ok, saved} =
            Research.save_report(user_id, %{
              ticker: clean_ticker,
              company_name: memo["company_name"],
              provider: engine.provider,
              model: engine.model,
              action: memo["action"],
              conviction: memo["conviction"],
              current_price: memo["current_price"],
              fair_value_low: memo["fair_value_low"],
              fair_value_high: memo["fair_value_high"],
              currency: memo["currency"],
              summary: memo["summary"],
              report_json: report_json
            })

          {:ok, %{report: saved, memo: report_json, trace: trace, engine: engine}}
        else
          {:ok, %{report: nil, memo: report_json, trace: trace, engine: engine}}
        end
      end
    end
  end

  defp resolve_engine(user_id, opts) do
    resolved = Preferences.resolved_ai_engine(user_id)
    ai_cfg = Application.get_env(:equity_dashboard, :ai, [])

    provider = Keyword.get(opts, :provider) || resolved.provider

    default_model =
      case provider do
        "gemini" -> Keyword.get(ai_cfg, :gemini_model, "gemini-2.5-pro")
        "antigravity" -> Keyword.get(ai_cfg, :antigravity_agent, "antigravity-preview-09-2026")
        _ -> Keyword.get(ai_cfg, :anthropic_model, "claude-sonnet-4-6")
      end

    model =
      Keyword.get(opts, :model) ||
        if(provider == resolved.provider, do: resolved.model, else: default_model)

    %{
      provider: provider,
      model: model,
      antigravity_model: Keyword.get(ai_cfg, :antigravity_model)
    }
  end

  defp fetch_api_key(provider, opts) do
    ai_cfg = Application.get_env(:equity_dashboard, :ai, [])

    key =
      Keyword.get(opts, :api_key) ||
        case provider do
          "anthropic" ->
            Keyword.get(ai_cfg, :anthropic_api_key) || System.get_env("ANTHROPIC_API_KEY")

          p when p in ["gemini", "antigravity"] ->
            Keyword.get(ai_cfg, :gemini_api_key) || System.get_env("GEMINI_API_KEY")

          _ ->
            nil
        end

    if is_binary(key) and String.trim(key) != "" do
      {:ok, String.trim(key)}
    else
      env_name = if provider == "anthropic", do: "ANTHROPIC_API_KEY", else: "GEMINI_API_KEY"
      {:error, "Missing #{env_name}. Configure it in your environment or switch AI provider in Settings."}
    end
  end

  defp dispatch_agent(%{provider: "anthropic", model: model}, api_key, ticker, ctx, opts) do
    AnthropicAgent.run(api_key, model, ticker, ctx, opts)
  end

  defp dispatch_agent(%{provider: "gemini", model: model}, api_key, ticker, ctx, opts) do
    GeminiAgent.run_gemini(api_key, model, ticker, ctx, opts)
  end

  defp dispatch_agent(%{provider: "antigravity", model: agent, antigravity_model: ag_model}, api_key, ticker, ctx, opts) do
    GeminiAgent.run_antigravity(api_key, agent, ag_model, ticker, ctx, opts)
  end

  defp dispatch_agent(%{provider: other}, _api_key, _ticker, _ctx, _opts) do
    {:error, "Unsupported AI provider: #{inspect(other)}"}
  end

  defp build_step_callback(opts) do
    user_cb = Keyword.get(opts, :on_step)
    notify_pid = Keyword.get(opts, :notify_pid)

    fn step ->
      enriched = Map.put_new(step, :at, DateTime.utc_now())
      if is_function(user_cb, 1), do: user_cb.(enriched)
      if is_pid(notify_pid), do: send(notify_pid, {:agent_step, enriched})
      :ok
    end
  end
end
