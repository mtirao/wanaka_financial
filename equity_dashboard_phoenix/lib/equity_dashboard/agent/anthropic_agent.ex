defmodule EquityDashboard.Agent.AnthropicAgent do
  @moduledoc """
  Multi-turn Anthropic Messages API tool-use agent (`POST /v1/messages`).
  Executes our 6 deterministic Elixir equity & company research tools (in parallel
  when Claude invokes multiple tools per turn) plus optional Anthropic native
  `web_search_20250305`, streaming live step events back to the caller.
  """

  alias EquityDashboard.Agent.{Memo, Tools}

  @url "https://api.anthropic.com/v1/messages"
  @anthropic_version "2023-06-01"
  @default_max_steps 8
  @default_max_tokens 4096

  @doc """
  Runs the multi-turn research loop for `ticker` and returns
  `{:ok, %{raw_text: String.t(), trace: list(), facts: map()}}` or `{:error, String.t()}`.
  """
  def run(api_key, model, ticker, ctx, opts \\ [])
      when is_binary(api_key) and api_key != "" and is_binary(model) do
    max_steps = Keyword.get(opts, :max_steps, @default_max_steps)
    enable_web_search = Keyword.get(opts, :enable_web_search, true)
    req_opts = Keyword.get(opts, :req_options, [])
    on_step = Keyword.get(opts, :on_step, fn _ -> :ok end)

    tools = Tools.anthropic_tools(enable_web_search: enable_web_search)
    messages = [%{role: "user", content: Memo.user_prompt(ticker, opts)}]

    on_step.(%{
      type: :thinking,
      tool: nil,
      label: "Starting Anthropic Claude (#{model}) equity & company research for #{String.upcase(ticker)}"
    })

    loop(api_key, model, tools, messages, ctx, req_opts, on_step, 1, max_steps, [], %{})
  end

  defp loop(api_key, model, _tools, messages, _ctx, req_opts, on_step, step, max_steps, trace, facts)
       when step > max_steps do
    # Ask for a final synthesis without tools so the user still gets a structured memo
    final_messages =
      messages ++
        [
          %{
            role: "user",
            content:
              "You have gathered enough research. Now produce ONLY the final structured JSON research memo with no further tool calls."
          }
        ]

    on_step.(%{type: :synthesizing, tool: nil, label: "Synthesizing final investment research memo"})

    case post_messages(api_key, model, [], final_messages, req_opts) do
      {:ok, %{"content" => blocks}} ->
        {:ok, %{raw_text: extract_text(blocks), trace: Enum.reverse(trace), facts: facts}}

      {:error, msg} ->
        {:error, msg}
    end
  end

  defp loop(api_key, model, tools, messages, ctx, req_opts, on_step, step, max_steps, trace, facts) do
    case post_messages(api_key, model, tools, messages, req_opts) do
      {:ok, %{"stop_reason" => "refusal"}} ->
        {:error, "Anthropic declined to generate this research memo."}

      {:ok, %{"stop_reason" => "tool_use", "content" => blocks}} when is_list(blocks) ->
        tool_calls = Enum.filter(blocks, &match?(%{"type" => "tool_use"}, &1))
        server_uses = Enum.filter(blocks, &match?(%{"type" => "server_tool_use"}, &1))

        Enum.each(server_uses, fn su ->
          on_step.(%{
            type: :tool_call,
            tool: su["name"] || "web_search",
            label: Tools.step_label(su["name"] || "web_search", su["input"] || %{})
          })
        end)

        {tool_results, new_trace, new_facts} = execute_tool_calls(tool_calls, ctx, on_step, trace, facts)

        next_messages =
          messages ++
            [
              %{role: "assistant", content: blocks},
              %{role: "user", content: tool_results}
            ]

        loop(api_key, model, tools, next_messages, ctx, req_opts, on_step, step + 1, max_steps, new_trace, new_facts)

      {:ok, %{"stop_reason" => "pause_turn", "content" => blocks}} when is_list(blocks) ->
        on_step.(%{type: :tool_call, tool: "web_search", label: "Continuing live web search synthesis"})
        next_messages = messages ++ [%{role: "assistant", content: blocks}]
        loop(api_key, model, tools, next_messages, ctx, req_opts, on_step, step + 1, max_steps, trace, facts)

      {:ok, %{"content" => blocks}} when is_list(blocks) ->
        on_step.(%{type: :done, tool: nil, label: "Structured research memo complete"})
        {:ok, %{raw_text: extract_text(blocks), trace: Enum.reverse(trace), facts: facts}}

      {:error, msg} ->
        {:error, msg}
    end
  end

  defp execute_tool_calls(tool_calls, ctx, on_step, trace, facts) do
    Enum.each(tool_calls, fn tc ->
      on_step.(%{
        type: :tool_call,
        tool: tc["name"],
        label: Tools.step_label(tc["name"], tc["input"] || %{})
      })
    end)

    executed =
      tool_calls
      |> Task.async_stream(
        fn tc ->
          name = tc["name"]
          input = tc["input"] || %{}
          started = System.monotonic_time(:millisecond)
          {:ok, output} = Tools.execute(name, input, ctx)
          elapsed_ms = System.monotonic_time(:millisecond) - started
          {tc["id"], name, input, output, elapsed_ms}
        end,
        max_concurrency: 6,
        timeout: 25_000,
        on_timeout: :kill_task
      )
      |> Enum.zip(tool_calls)
      |> Enum.map(fn
        {{:ok, result}, _tc} ->
          result

        {{:exit, _reason}, tc} ->
          {tc["id"], tc["name"], tc["input"] || %{}, %{error: "Tool execution timed out"}, 25_000}
      end)

    {results_rev, trace2, facts2} =
      Enum.reduce(executed, {[], trace, facts}, fn {id, name, input, output, elapsed_ms}, {res_acc, tr_acc, f_acc} ->
        block = %{
          type: "tool_result",
          tool_use_id: id,
          content: Jason.encode!(output)
        }

        trace_entry = %{
          tool: name,
          label: Tools.step_label(name, input),
          elapsed_ms: elapsed_ms,
          ok: not Map.has_key?(output, :error)
        }

        updated_facts = absorb_facts(f_acc, name, output)
        {[block | res_acc], [trace_entry | tr_acc], updated_facts}
      end)

    {Enum.reverse(results_rev), trace2, facts2}
  end

  defp post_messages(api_key, model, tools, messages, req_opts) do
    payload =
      %{
        model: model,
        max_tokens: @default_max_tokens,
        system: Memo.system_prompt(),
        messages: messages
      }
      |> then(fn p -> if tools != [], do: Map.put(p, :tools, tools), else: p end)

    case Req.post(
           [
             url: @url,
             headers: [
               {"x-api-key", api_key},
               {"anthropic-version", @anthropic_version},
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
          _ -> {:error, "Could not parse Anthropic API JSON response."}
        end

      {:ok, %{status: status, body: body}} when status in [401, 403] ->
        detail = extract_error_detail(body)
        {:error, "Anthropic authentication failed (HTTP #{status}#{detail_suffix(detail)}). Check ANTHROPIC_API_KEY."}

      {:ok, %{status: 402, body: body}} ->
        detail = extract_error_detail(body)
        {:error, "Anthropic billing/credits required (HTTP 402#{detail_suffix(detail)})."}

      {:ok, %{status: 429, body: body}} ->
        detail = extract_error_detail(body)
        {:error, "Anthropic rate limit reached (HTTP 429#{detail_suffix(detail)}). Please retry shortly."}

      {:ok, %{status: status, body: body}} ->
        detail = extract_error_detail(body)
        {:error, "Anthropic request failed (HTTP #{status}#{detail_suffix(detail)})."}

      {:error, _} ->
        {:error, "Anthropic research failed due to an upstream network error."}
    end
  end

  defp extract_text(blocks) do
    blocks
    |> Enum.flat_map(fn
      %{"type" => "text", "text" => t} when is_binary(t) -> [String.trim(t)]
      _ -> []
    end)
    |> Enum.reject(&(&1 == ""))
    |> Enum.join("\n")
  end

  defp extract_error_detail(body) when is_binary(body) do
    case Jason.decode(body) do
      {:ok, %{"error" => %{"message" => msg}}} when is_binary(msg) and msg != "" ->
        String.slice(String.trim(msg), 0, 220)

      _ ->
        nil
    end
  end

  defp extract_error_detail(_), do: nil
  defp detail_suffix(nil), do: ""
  defp detail_suffix(detail), do: ": #{detail}"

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
