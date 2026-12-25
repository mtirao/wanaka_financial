defmodule EquityDashboard.Agent.GeminiAgent do
  @moduledoc """
  Google Gemini multi-turn function-calling agent (`v1beta/models/:generateContent`)
  plus Interactions API support for Gemini 4 models (`/v1/interactions`) and the
  managed Antigravity Agent (`/v1beta/interactions`).
  """

  alias EquityDashboard.Agent.{Memo, Tools}

  @generate_base "https://generativelanguage.googleapis.com/v1beta/models"
  @v1_interactions "https://generativelanguage.googleapis.com/v1/interactions"
  @v1beta_interactions "https://generativelanguage.googleapis.com/v1beta/interactions"
  @default_max_steps 8

  @doc """
  Runs a multi-turn Gemini function-calling research session for `ticker`
  (or pre-gathered dossier + Interactions API for `gemini-4-*` models).
  """
  def run_gemini(api_key, model, ticker, ctx, opts \\ [])
      when is_binary(api_key) and api_key != "" and is_binary(model) do
    if String.starts_with?(model, "gemini-4-") do
      run_dossier_interaction(:gemini_v1, api_key, model, nil, ticker, ctx, opts)
    else
      run_function_calling_loop(api_key, model, ticker, ctx, opts)
    end
  end

  @doc """
  Runs the managed Antigravity Agent (`v1beta/interactions`) pre-seeded with our
  6 parallel research tool dossiers so the agent receives exact real-time technicals,
  fundamentals, SEC filings, news, and the user's Wanaka Investor Profile.
  """
  def run_antigravity(api_key, agent, model_override, ticker, ctx, opts \\ [])
      when is_binary(api_key) and api_key != "" and is_binary(agent) do
    run_dossier_interaction(:antigravity, api_key, agent, model_override, ticker, ctx, opts)
  end

  # ------------------------------------------------------------------ Gemini Function Calling Loop

  defp run_function_calling_loop(api_key, model, ticker, ctx, opts) do
    max_steps = Keyword.get(opts, :max_steps, @default_max_steps)
    req_opts = Keyword.get(opts, :req_options, [])
    on_step = Keyword.get(opts, :on_step, fn _ -> :ok end)

    contents = [
      %{
        role: "user",
        parts: [%{text: Memo.user_prompt(ticker, opts)}]
      }
    ]

    on_step.(%{
      type: :thinking,
      tool: nil,
      label: "Starting Google Gemini (#{model}) equity & company research for #{String.upcase(ticker)}"
    })

    fc_loop(api_key, model, contents, ctx, req_opts, on_step, 1, max_steps, [], %{})
  end

  defp fc_loop(api_key, model, contents, _ctx, req_opts, on_step, step, max_steps, trace, facts)
       when step > max_steps do
    final_contents =
      contents ++
        [
          %{
            role: "user",
            parts: [
              %{
                text:
                  "You have gathered enough research. Now respond ONLY with the final structured JSON research memo and no further function calls."
              }
            ]
          }
        ]

    on_step.(%{type: :synthesizing, tool: nil, label: "Synthesizing final investment research memo"})

    case post_generate_content(api_key, model, final_contents, false, req_opts) do
      {:ok, resp} ->
        {:ok, %{raw_text: extract_gemini_text(resp), trace: Enum.reverse(trace), facts: facts}}

      {:error, msg} ->
        {:error, msg}
    end
  end

  defp fc_loop(api_key, model, contents, ctx, req_opts, on_step, step, max_steps, trace, facts) do
    case post_generate_content(api_key, model, contents, true, req_opts) do
      {:ok, resp} ->
        candidate_content = get_in(resp, ["candidates", Access.at(0), "content"])
        parts = (candidate_content && candidate_content["parts"]) || []
        fn_calls = Enum.filter(parts, &Map.has_key?(&1, "functionCall"))

        if fn_calls != [] do
          {fn_response_parts, new_trace, new_facts} =
            execute_gemini_calls(fn_calls, ctx, on_step, trace, facts)

          next_contents =
            contents ++
              [
                candidate_content,
                %{role: "user", parts: fn_response_parts}
              ]

          fc_loop(api_key, model, next_contents, ctx, req_opts, on_step, step + 1, max_steps, new_trace, new_facts)
        else
          on_step.(%{type: :done, tool: nil, label: "Structured research memo complete"})
          {:ok, %{raw_text: extract_gemini_text(resp), trace: Enum.reverse(trace), facts: facts}}
        end

      {:error, msg} ->
        {:error, msg}
    end
  end

  defp execute_gemini_calls(fn_calls, ctx, on_step, trace, facts) do
    Enum.each(fn_calls, fn %{"functionCall" => fc} ->
      on_step.(%{
        type: :tool_call,
        tool: fc["name"],
        label: Tools.step_label(fc["name"], fc["args"] || %{})
      })
    end)

    executed =
      fn_calls
      |> Task.async_stream(
        fn %{"functionCall" => fc} ->
          name = fc["name"]
          args = fc["args"] || %{}
          started = System.monotonic_time(:millisecond)
          {:ok, output} = Tools.execute(name, args, ctx)
          elapsed_ms = System.monotonic_time(:millisecond) - started
          {name, args, output, elapsed_ms}
        end,
        max_concurrency: 6,
        timeout: 25_000,
        on_timeout: :kill_task
      )
      |> Enum.zip(fn_calls)
      |> Enum.map(fn
        {{:ok, result}, _fc} ->
          result

        {{:exit, _}, %{"functionCall" => fc}} ->
          {fc["name"], fc["args"] || %{}, %{error: "Tool execution timed out"}, 25_000}
      end)

    {parts_rev, trace2, facts2} =
      Enum.reduce(executed, {[], trace, facts}, fn {name, args, output, elapsed_ms}, {p_acc, tr_acc, f_acc} ->
        part = %{
          functionResponse: %{
            name: name,
            response: %{result: output}
          }
        }

        trace_entry = %{
          tool: name,
          label: Tools.step_label(name, args),
          elapsed_ms: elapsed_ms,
          ok: not Map.has_key?(output, :error)
        }

        updated_facts = absorb_facts(f_acc, name, output)
        {[part | p_acc], [trace_entry | tr_acc], updated_facts}
      end)

    {Enum.reverse(parts_rev), trace2, facts2}
  end

  defp post_generate_content(api_key, model, contents, include_tools?, req_opts) do
    url = "#{@generate_base}/#{URI.encode_www_form(model)}:generateContent"

    payload =
      %{
        systemInstruction: %{parts: [%{text: Memo.system_prompt()}]},
        contents: contents,
        generationConfig: %{temperature: 0.2}
      }
      |> then(fn p ->
        if include_tools? do
          Map.put(p, :tools, [%{functionDeclarations: Tools.gemini_function_declarations()}])
        else
          p
        end
      end)

    case Req.post(
           [
             url: url,
             headers: [
               {"x-goog-api-key", api_key},
               {"content-type", "application/json"}
             ],
             json: payload,
             receive_timeout: 60_000,
             decode_body: false,
             retry: false
           ] ++ req_opts
         ) do
      {:ok, %{status: 200, body: body}} when is_binary(body) ->
        case Jason.decode(body) do
          {:ok, map} when is_map(map) -> {:ok, map}
          _ -> {:error, "Could not parse Gemini API JSON response."}
        end

      {:ok, %{status: status, body: body}} ->
        {:error, format_google_error("Gemini", status, body)}

      {:error, _} ->
        {:error, "Gemini research failed due to an upstream network error."}
    end
  end

  defp extract_gemini_text(resp) do
    parts = get_in(resp, ["candidates", Access.at(0), "content", "parts"]) || []

    parts
    |> Enum.flat_map(fn
      %{"text" => t} when is_binary(t) -> [String.trim(t)]
      _ -> []
    end)
    |> Enum.reject(&(&1 == ""))
    |> Enum.join("\n")
  end

  # ------------------------------------------------------------------ Interactions API (Gemini 4 & Antigravity)

  defp run_dossier_interaction(mode, api_key, target, model_override, ticker, ctx, opts) do
    req_opts = Keyword.get(opts, :req_options, [])
    on_step = Keyword.get(opts, :on_step, fn _ -> :ok end)
    up_ticker = String.upcase(ticker)
    label = if mode == :antigravity, do: "Antigravity", else: "Gemini"

    on_step.(%{
      type: :thinking,
      tool: nil,
      label: "Gathering full equity, company, SEC & portfolio dossier for #{up_ticker}"
    })

    {dossier, trace, facts} = gather_full_dossier(up_ticker, ctx, on_step)

    on_step.(%{
      type: :synthesizing,
      tool: nil,
      label: "Synthesizing investment memo with #{label} (#{target})"
    })

    prompt = """
    #{Memo.system_prompt()}

    #{Memo.user_prompt(up_ticker, opts)}

    Below is the complete real-time research dossier gathered from market data, company fundamentals, SEC EDGAR, company news, earnings history, and the user's personal Wanaka portfolio & Investor Profile:

    #{Jason.encode!(dossier)}

    Respond ONLY with the single valid JSON research memo object. Do not create files.
    """

    {url, payload, timeout_ms} =
      case mode do
        :antigravity ->
          p =
            %{agent: target, input: prompt, environment: "remote"}
            |> then(fn m ->
              if is_binary(model_override) and model_override != "" do
                Map.put(m, :agent_config, %{type: "antigravity", model: model_override})
              else
                m
              end
            end)

          {@v1beta_interactions, p, 120_000}

        :gemini_v1 ->
          {@v1_interactions, %{model: target, input: prompt, store: false}, 60_000}
      end

    case Req.post(
           [
             url: url,
             headers: [
               {"x-goog-api-key", api_key},
               {"content-type", "application/json"}
             ],
             json: payload,
             receive_timeout: timeout_ms,
             decode_body: false,
             retry: false
           ] ++ req_opts
         ) do
      {:ok, %{status: 200, body: body}} when is_binary(body) ->
        case parse_interaction_text(body, label) do
          {:ok, text} ->
            on_step.(%{type: :done, tool: nil, label: "Structured research memo complete"})
            {:ok, %{raw_text: text, trace: trace, facts: facts}}

          {:error, msg} ->
            {:error, msg}
        end

      {:ok, %{status: status, body: body}} ->
        {:error, format_google_error(label, status, body)}

      {:error, _} ->
        {:error, "#{label} research failed due to an upstream network error."}
    end
  end

  defp gather_full_dossier(ticker, ctx, on_step) do
    tool_list = Tools.tool_names()

    Enum.each(tool_list, fn name ->
      on_step.(%{type: :tool_call, tool: name, label: Tools.step_label(name, %{"ticker" => ticker})})
    end)

    results =
      tool_list
      |> Task.async_stream(
        fn name ->
          started = System.monotonic_time(:millisecond)
          {:ok, output} = Tools.execute(name, %{"ticker" => ticker}, ctx)
          elapsed_ms = System.monotonic_time(:millisecond) - started
          {name, output, elapsed_ms}
        end,
        max_concurrency: 6,
        timeout: 25_000,
        on_timeout: :kill_task
      )
      |> Enum.zip(tool_list)
      |> Enum.map(fn
        {{:ok, res}, _name} -> res
        {{:exit, _}, name} -> {name, %{error: "Tool timed out"}, 25_000}
      end)

    {dossier, trace_rev, facts} =
      Enum.reduce(results, {%{}, [], %{}}, fn {name, output, elapsed_ms}, {d_acc, t_acc, f_acc} ->
        entry = %{
          tool: name,
          label: Tools.step_label(name, %{"ticker" => ticker}),
          elapsed_ms: elapsed_ms,
          ok: not Map.has_key?(output, :error)
        }

        {Map.put(d_acc, name, output), [entry | t_acc], absorb_facts(f_acc, name, output)}
      end)

    {dossier, Enum.reverse(trace_rev), facts}
  end

  defp parse_interaction_text(raw, label) do
    case Jason.decode(raw) do
      {:ok, %{"status" => "failed"} = resp} ->
        msg =
          case resp["error"] do
            %{"message" => m} when is_binary(m) and m != "" -> m
            m when is_binary(m) and m != "" -> m
            _ -> "interaction failed"
          end

        {:error, "#{label} interaction failed: #{msg}"}

      {:ok, %{"steps" => steps}} when is_list(steps) ->
        trailing =
          steps
          |> Enum.reverse()
          |> Enum.take_while(&match?(%{"type" => "model_output"}, &1))
          |> Enum.reverse()

        chosen =
          if trailing != [] do
            trailing
          else
            case steps |> Enum.reverse() |> Enum.find(&match?(%{"type" => "model_output"}, &1)) do
              nil -> []
              step -> [step]
            end
          end

        text =
          chosen
          |> Enum.flat_map(fn
            %{"content" => blocks} when is_list(blocks) -> blocks
            _ -> []
          end)
          |> extract_interaction_blocks()

        {:ok, text}

      {:ok, %{"outputs" => outputs}} when is_list(outputs) ->
        {:ok, extract_interaction_blocks(outputs)}

      _ ->
        {:error, "Could not parse #{label} interaction response."}
    end
  end

  defp extract_interaction_blocks(blocks) do
    blocks
    |> Enum.flat_map(fn
      %{"type" => "text", "text" => t} when is_binary(t) -> [String.trim(t)]
      %{"text" => t} when is_binary(t) -> [String.trim(t)]
      _ -> []
    end)
    |> Enum.reject(&(&1 == ""))
    |> Enum.join("\n")
  end

  defp format_google_error(label, status, body) do
    detail =
      case is_binary(body) && Jason.decode(body) do
        {:ok, %{"error" => %{"message" => msg}}} when is_binary(msg) and msg != "" ->
          String.slice(String.trim(msg), 0, 220)

        _ ->
          nil
      end

    suffix = if detail, do: ": #{detail}", else: ""

    case status do
      s when s in [401, 403] ->
        "#{label} authentication failed (HTTP #{s}#{suffix}). Check GEMINI_API_KEY."

      402 ->
        "#{label} billing/credits required (HTTP 402#{suffix}). Check Google AI Studio billing."

      429 ->
        "#{label} rate limit reached (HTTP 429#{suffix}). Please retry shortly."

      s ->
        "#{label} request failed (HTTP #{s}#{suffix})."
    end
  end

  defp absorb_facts(facts, "get_technical_analysis", %{current_price: p} = out) when is_number(p) do
    facts
    |> Map.put(:current_price, p)
    |> Map.put_new(:currency, out[:currency])
    |> Map.put_new(:company_name, out[:company_name])
  end

  defp absorb_facts(facts, "get_company_fundamentals", %{profile: %{company_name: name}} = out) do
    facts
    |> then(fn f -> if is_binary(name) and name != "", do: Map.put(f, :company_name, name), else: f end)
    |> Map.put_new(:currency, out[:currency])
    |> then(fn f ->
      case get_in(out, [:financials, :current_price]) do
        p when is_number(p) -> Map.put_new(f, :current_price, p)
        _ -> f
      end
    end)
  end

  defp absorb_facts(facts, _tool, _output), do: facts
end
