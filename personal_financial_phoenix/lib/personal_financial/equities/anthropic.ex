defmodule PersonalFinancial.Equities.Anthropic do
  @moduledoc """
  Anthropic Messages API client for plain-language equity signal narratives,
  matching `AnthropicClient.hs`.
  """

  @url "https://api.anthropic.com/v1/messages"

  def build_prompt(ev) do
    ind = ev.indicators
    score_txt = if(ev.score >= 0, do: "+#{ev.score}", else: "#{ev.score}")
    reasons_txt = Enum.map_join(ev.reasons, "\n", &"  - #{&1}")

    """
    You are an equity research analyst writing concise, plain-language summaries
    for retail investors. Given the technical analysis below for #{ev.ticker}, write
    ONE paragraph (3-5 sentences) explaining:
    - What the data suggests (bullish / bearish / neutral)
    - Which specific indicators are driving the signal
    - Any notable risks or caveats
    - Whether the signal is worth acting on right now

    Be factual, avoid jargon, and do not give direct financial advice.

    Technical snapshot for #{ev.ticker}:
      Signal : #{ev.signal} (score #{score_txt})
      Price  : #{fmt(ind.close, 2)}
      RSI    : #{opt_fmt(ind.rsi, 1)}
      MACD histogram : #{opt_fmt(ind.macd_histogram, 4)}
      Bollinger %B   : #{opt_fmt(ind.bb_pct_b, 2)}
      SMA-50 / SMA-200 : #{opt_fmt(ind.sma50, 2)} / #{opt_fmt(ind.sma200, 2)}
      Volume spike   : #{if ind.volume_spike, do: "Yes", else: "No"}

    Key reasons:
    #{reasons_txt}
    """
  end

  def generate_summary(api_key, model, ev) when is_binary(api_key) and api_key != "" do
    payload = %{
      model: model,
      max_tokens: 512,
      messages: [%{role: "user", content: build_prompt(ev)}]
    }

    case Req.post(@url,
           headers: [
             {"x-api-key", api_key},
             {"anthropic-version", "2023-06-01"},
             {"content-type", "application/json"}
           ],
           json: payload,
           receive_timeout: 20_000,
           decode_body: false,
           retry: false
         ) do
      {:ok, %{status: 200, body: body}} ->
        parse_response(body)

      {:ok, %{status: status}} when status in [401, 403] ->
        {:error, "AI summary skipped: Anthropic authentication failed."}

      {:ok, %{status: status}} ->
        {:error, "AI summary could not be generated (Anthropic HTTP #{status})."}

      {:error, _} ->
        {:error, "AI summary could not be generated due to an upstream network error."}
    end
  end

  def parse_response(raw) when is_binary(raw) do
    case Jason.decode(raw) do
      {:ok, %{"stop_reason" => "refusal"}} ->
        {:ok, nil}

      {:ok, %{"content" => blocks}} when is_list(blocks) ->
        text =
          blocks
          |> Enum.flat_map(fn
            %{"type" => "text", "text" => t} when is_binary(t) -> [String.trim(t)]
            _ -> []
          end)
          |> Enum.reject(&(&1 == ""))
          |> Enum.join("\n")

        {:ok, if(text == "", do: nil, else: text)}

      _ ->
        {:error, "AI summary could not be parsed from Anthropic response."}
    end
  end

  defp opt_fmt(nil, _d), do: "N/A"
  defp opt_fmt(x, d), do: fmt(x, d)
  defp fmt(x, d), do: :erlang.float_to_binary(x * 1.0, decimals: d)
end
