defmodule PersonalFinancial.Fx.Client do
  @moduledoc """
  HTTP clients and JSON parsers for live & historical USD-anchored exchange-rate
  providers (ExchangeRate-API, Currency API jsDelivr + Cloudflare, Frankfurter/ECB,
  and custom URLs), matching `FxClient.hs`.
  """

  alias PersonalFinancial.Fx.Math

  @user_agent "wanaka-personal-financial/0.1 (+https://github.com/wanaka)"
  @exchange_rate_api_url "https://open.er-api.com/v6/latest/USD"
  @currency_api_primary_url "https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/usd.json"
  @currency_api_mirror_url "https://latest.currency-api.pages.dev/v1/currencies/usd.json"
  @frankfurter_api_url "https://api.frankfurter.dev/v1/latest?base=USD"

  def parse_provider(raw_name, raw_url \\ nil) do
    name = (raw_name || "") |> String.trim() |> String.downcase()

    url =
      case raw_url do
        u when is_binary(u) ->
          s = String.trim(u)
          if s == "", do: nil, else: s

        _ ->
          nil
      end

    case name do
      "static" -> :static
      "exchangerate-api" -> :exchange_rate
      "er-api" -> :exchange_rate
      "currency-api" -> :currency_api
      "frankfurter" -> :frankfurter
      "ecb" -> :frankfurter
      "custom" -> if(url, do: {:custom, url}, else: :auto)
      _ -> if(url, do: {:custom, url}, else: :auto)
    end
  end

  def currency_api_historical_url(%Date{} = day) do
    "https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@#{Date.to_iso8601(day)}/v1/currencies/usd.json"
  end

  def currency_api_mirror_historical_url(%Date{} = day) do
    "https://#{Date.to_iso8601(day)}.currency-api.pages.dev/v1/currencies/usd.json"
  end

  def frankfurter_historical_url(%Date{} = day) do
    "https://api.frankfurter.dev/v1/#{Date.to_iso8601(day)}?base=USD"
  end

  def fetch_fx_snapshot(timeout_seconds, provider, today \\ Date.utc_today()) do
    run_provider_chain(timeout_seconds, today, provider_chain(provider))
  end

  def fetch_historical_fx_snapshot(timeout_seconds, provider, %Date{} = day) do
    run_provider_chain(timeout_seconds, day, historical_provider_chain(provider, day))
  end

  defp provider_chain(:auto) do
    [
      {@exchange_rate_api_url, "ExchangeRate-API", &parse_exchange_rate_api/2},
      {@currency_api_primary_url, "Currency API (jsDelivr)", &parse_currency_api(&1, "Currency API (jsDelivr)", &2)},
      {@currency_api_mirror_url, "Currency API (Cloudflare)", &parse_currency_api(&1, "Currency API (Cloudflare)", &2)},
      {@frankfurter_api_url, "ECB (Frankfurter)", &parse_frankfurter_api/2}
    ]
  end

  defp provider_chain(:exchange_rate), do: [{@exchange_rate_api_url, "ExchangeRate-API", &parse_exchange_rate_api/2}]

  defp provider_chain(:currency_api) do
    [
      {@currency_api_primary_url, "Currency API (jsDelivr)", &parse_currency_api(&1, "Currency API (jsDelivr)", &2)},
      {@currency_api_mirror_url, "Currency API (Cloudflare)", &parse_currency_api(&1, "Currency API (Cloudflare)", &2)}
    ]
  end

  defp provider_chain(:frankfurter), do: [{@frankfurter_api_url, "ECB (Frankfurter)", &parse_frankfurter_api/2}]

  defp provider_chain({:custom, url}),
    do: [{url, "Custom FX provider", &parse_any_fx_payload(&1, "Custom FX provider", &2)}]

  defp provider_chain(:static), do: []

  defp historical_provider_chain(:static, _day), do: []

  defp historical_provider_chain(:currency_api, day) do
    [
      {currency_api_historical_url(day), "Currency API (jsDelivr)", &parse_currency_api(&1, "Currency API (jsDelivr)", &2)},
      {currency_api_mirror_historical_url(day), "Currency API (Cloudflare)",
       &parse_currency_api(&1, "Currency API (Cloudflare)", &2)}
    ]
  end

  defp historical_provider_chain(:frankfurter, day) do
    [{frankfurter_historical_url(day), "ECB (Frankfurter)", &parse_frankfurter_api/2}]
  end

  defp historical_provider_chain(_provider, day) do
    [
      {currency_api_historical_url(day), "Currency API (jsDelivr)", &parse_currency_api(&1, "Currency API (jsDelivr)", &2)},
      {currency_api_mirror_historical_url(day), "Currency API (Cloudflare)",
       &parse_currency_api(&1, "Currency API (Cloudflare)", &2)},
      {frankfurter_historical_url(day), "ECB (Frankfurter)", &parse_frankfurter_api/2}
    ]
  end

  defp run_provider_chain(_timeout_seconds, _default_day, []) do
    {:error, "No FX provider configured for this request."}
  end

  defp run_provider_chain(timeout_seconds, default_day, steps) do
    timeout_ms = max(1, timeout_seconds) * 1_000

    Enum.reduce_while(steps, [], fn {url, label, parser}, errs ->
      case fetch_url(url, label, timeout_ms, fn body -> parser.(default_day, body) end) do
        {:ok, snap} -> {:halt, {:ok, snap}}
        {:error, err} -> {:cont, [err | errs]}
      end
    end)
    |> case do
      {:ok, snap} -> {:ok, snap}
      errs -> {:error, "All FX providers failed: #{errs |> Enum.reverse() |> Enum.join("; ")}"}
    end
  end

  defp fetch_url(url, label, timeout_ms, parser) do
    case Req.get(url,
           headers: [{"user-agent", @user_agent}, {"accept", "application/json"}],
           receive_timeout: timeout_ms,
           decode_body: false,
           retry: false
         ) do
      {:ok, %{status: 200, body: body}} when is_binary(body) ->
        parser.(body)

      {:ok, %{status: status}} ->
        {:error, "#{label}: HTTP #{status}"}

      {:error, _reason} ->
        {:error, "#{label}: network error"}
    end
  end

  # ------------------------------------------------------------------ Pure Parsers

  def parse_exchange_rate_api(today, raw, source_label \\ "ExchangeRate-API") do
    with {:ok, payload} <- decode_json_object(raw, source_label),
         :ok <- check_er_result(payload, source_label),
         :ok <- check_usd_base(payload["base_code"] || payload["base"], source_label),
         {:ok, raw_rates} <- fetch_rates_map(payload["rates"] || payload["conversion_rates"], source_label) do
      rates = Math.sanitize_per_usd_rates(raw_rates)

      as_of =
        unix_to_date(payload["time_last_update_unix"] || payload["timestamp"]) ||
          parse_date(payload["date"]) ||
          today

      if map_size(rates) < 2 do
        {:error, "#{source_label}: returned no usable exchange rates"}
      else
        {:ok, %{as_of: as_of, source: source_label, per_usd_rates: rates}}
      end
    end
  end

  def parse_currency_api(today, source_label, raw) do
    with {:ok, payload} <- decode_json_object(raw, source_label),
         {:ok, raw_rates} <- fetch_rates_map(payload["usd"], source_label) do
      rates = Math.sanitize_per_usd_rates(raw_rates)
      as_of = parse_date(payload["date"]) || today

      if map_size(rates) < 2 do
        {:error, "#{source_label}: returned no usable exchange rates"}
      else
        {:ok, %{as_of: as_of, source: source_label, per_usd_rates: rates}}
      end
    end
  end

  def parse_frankfurter_api(today, raw, source_label \\ "ECB (Frankfurter)") do
    with {:ok, payload} <- decode_json_object(raw, source_label),
         :ok <- check_usd_base(payload["base"], source_label),
         {:ok, raw_rates} <- fetch_rates_map(payload["rates"], source_label) do
      rates = Math.sanitize_per_usd_rates(raw_rates)
      as_of = parse_date(payload["date"]) || today

      if map_size(rates) < 2 do
        {:error, "#{source_label}: returned no usable exchange rates"}
      else
        {:ok, %{as_of: as_of, source: source_label, per_usd_rates: rates}}
      end
    end
  end

  def parse_any_fx_payload(today, source_label, raw) do
    with {:error, err1} <- parse_exchange_rate_api(today, raw, source_label),
         {:error, err2} <- parse_currency_api(today, source_label, raw),
         {:error, _err3} <- parse_frankfurter_api(today, raw, source_label) do
      {:error, "#{err1} / #{err2}"}
    end
  end

  defp decode_json_object(raw, label) when is_binary(raw) do
    case Jason.decode(raw) do
      {:ok, map} when is_map(map) -> {:ok, map}
      _ -> {:error, "#{label}: invalid JSON"}
    end
  end

  defp check_er_result(%{"result" => r} = p, label) when is_binary(r) do
    if String.downcase(r) == "success" do
      :ok
    else
      {:error, "#{label}: API error (#{p["error-type"] || r})"}
    end
  end

  defp check_er_result(_, _), do: :ok

  defp check_usd_base(nil, _label), do: :ok

  defp check_usd_base(base, label) when is_binary(base) do
    if String.upcase(String.trim(base)) == "USD" do
      :ok
    else
      {:error, "#{label}: expected USD base, got #{base}"}
    end
  end

  defp check_usd_base(other, label), do: {:error, "#{label}: expected USD base, got #{inspect(other)}"}

  defp fetch_rates_map(map, _label) when is_map(map), do: {:ok, map}
  defp fetch_rates_map(_, label), do: {:error, "#{label}: missing rates object"}

  defp unix_to_date(n) when is_integer(n) do
    case DateTime.from_unix(n) do
      {:ok, dt} -> DateTime.to_date(dt)
      _ -> nil
    end
  end

  defp unix_to_date(_), do: nil

  defp parse_date(s) when is_binary(s) do
    case Date.from_iso8601(String.trim(s)) do
      {:ok, d} -> d
      _ -> nil
    end
  end

  defp parse_date(_), do: nil
end
