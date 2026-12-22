defmodule PersonalFinancial.Equities.Gemini do
  @moduledoc """
  Google Gemini Interactions REST API client supporting both:
  - Direct Gemini 4 models on stable `v1` (`POST /v1/interactions`, e.g.
    `gemini-4-hydrogen`, `gemini-4-neon`, `gemini-4-carbon`, `gemini-3.5-flash-lite`), and
  - The managed Antigravity Agent on `v1beta` (`POST /v1beta/interactions`,
    `agent: "antigravity-preview-09-2026"`, `environment: "remote"`).

  Both authenticate with `GEMINI_API_KEY` via the `x-goog-api-key` header.
  """

  alias PersonalFinancial.Equities.Anthropic

  @v1_url "https://generativelanguage.googleapis.com/v1/interactions"
  @v1beta_url "https://generativelanguage.googleapis.com/v1beta/interactions"

  def build_antigravity_prompt(ev) do
    """
    #{Anthropic.build_prompt(ev)}
    Respond directly with that single concise paragraph (3-5 sentences) and do not create files.
    """
  end

  def generate_gemini_summary(api_key, model, ev) when is_binary(api_key) and api_key != "" do
    payload = %{
      model: model,
      input: Anthropic.build_prompt(ev),
      store: false
    }

    post_interaction(@v1_url, api_key, payload, 30_000, "Gemini")
  end

  def generate_antigravity_summary(api_key, agent, model, ev)
      when is_binary(api_key) and api_key != "" do
    payload =
      %{
        agent: agent,
        input: build_antigravity_prompt(ev),
        environment: "remote"
      }
      |> maybe_put_agent_config(model)

    post_interaction(@v1beta_url, api_key, payload, 120_000, "Antigravity")
  end

  defp maybe_put_agent_config(payload, model) when is_binary(model) and model != "" do
    Map.put(payload, :agent_config, %{type: "antigravity", model: model})
  end

  defp maybe_put_agent_config(payload, _model), do: payload

  defp post_interaction(url, api_key, payload, timeout_ms, label) do
    case Req.post(url,
           headers: [
             {"x-goog-api-key", api_key},
             {"content-type", "application/json"}
           ],
           json: payload,
           receive_timeout: timeout_ms,
           decode_body: false,
           retry: false
         ) do
      {:ok, %{status: 200, body: body}} ->
        parse_interaction_response(body, label)

      {:ok, %{status: status, body: body}} when status in [401, 403] ->
        detail = extract_error_detail(body)
        suffix = if(detail, do: ": #{detail}", else: " (check GEMINI_API_KEY)")
        {:error, "AI summary skipped: #{label} authentication failed#{suffix}."}

      {:ok, %{status: 402, body: body}} ->
        detail = extract_error_detail(body)
        suffix = if(detail, do: ": #{detail}", else: " — check AI Studio billing/credits")
        {:error, "AI summary unavailable (#{label} HTTP 402#{suffix})"}

      {:ok, %{status: 429, body: body}} ->
        detail = extract_error_detail(body)
        suffix = if(detail, do: " — #{detail}", else: "")
        {:error, "AI summary temporarily rate-limited by #{label} (HTTP 429#{suffix})."}

      {:ok, %{status: status, body: body}} ->
        detail = extract_error_detail(body)
        suffix = if(detail, do: ": #{detail}", else: "")
        {:error, "AI summary could not be generated (#{label} HTTP #{status}#{suffix})."}

      {:error, _} ->
        {:error, "AI summary could not be generated due to a #{label} network error."}
    end
  end

  def extract_error_detail(body) when is_binary(body) do
    case Jason.decode(body) do
      {:ok, %{"error" => %{"message" => msg}}} when is_binary(msg) ->
        trimmed = String.trim(msg)
        if trimmed == "", do: nil, else: String.slice(trimmed, 0, 260)

      _ ->
        nil
    end
  end

  def extract_error_detail(_), do: nil

  def parse_interaction_response(raw, label \\ "Gemini") when is_binary(raw) do
    case Jason.decode(raw) do
      {:ok, %{"status" => "failed"} = resp} ->
        msg =
          case resp["error"] do
            %{"message" => m} when is_binary(m) and m != "" -> m
            m when is_binary(m) and m != "" -> m
            _ -> "interaction failed"
          end

        {:error, "AI summary could not be generated (#{label}: #{msg})."}

      {:ok, %{"steps" => steps}} when is_list(steps) ->
        text = extract_trailing_model_text(steps)
        {:ok, if(text == "", do: nil, else: text)}

      {:ok, %{"outputs" => outputs}} when is_list(outputs) ->
        text = extract_text_blocks(outputs)
        {:ok, if(text == "", do: nil, else: text)}

      _ ->
        {:error, "AI summary could not be parsed from #{label} response."}
    end
  end

  defp extract_trailing_model_text(steps) do
    # Matches SDK `output_text`: last consecutive run of trailing model_output steps
    # (or falls back to the last model_output step present).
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

    chosen
    |> Enum.flat_map(fn
      %{"content" => blocks} when is_list(blocks) -> blocks
      _ -> []
    end)
    |> extract_text_blocks()
  end

  defp extract_text_blocks(blocks) do
    blocks
    |> Enum.flat_map(fn
      %{"type" => "text", "text" => t} when is_binary(t) -> [String.trim(t)]
      %{"text" => t} when is_binary(t) -> [String.trim(t)]
      _ -> []
    end)
    |> Enum.reject(&(&1 == ""))
    |> Enum.join("\n")
  end
end
