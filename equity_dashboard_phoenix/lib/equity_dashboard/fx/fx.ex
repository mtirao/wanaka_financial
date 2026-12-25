defmodule EquityDashboard.Fx do
  @moduledoc """
  Currency conversion backed by the shared `fx_rate_snapshots` table (with
  sensible static fallback rates for tests/offline mode).
  """
  import Ecto.Query

  alias EquityDashboard.Fx.FxRateSnapshot
  alias EquityDashboard.Repo

  @fallback_usd_rates %{
    "USD" => 1.0,
    "EUR" => 0.92,
    "GBP" => 0.79,
    "CHF" => 0.88,
    "CAD" => 1.38,
    "AUD" => 1.54,
    "JPY" => 154.0,
    "ARS" => 1050.0,
    "BRL" => 5.8,
    "MXN" => 20.0
  }

  def latest_rates do
    case Repo.one(from s in FxRateSnapshot, order_by: [desc: s.as_of], limit: 1) do
      %FxRateSnapshot{rates: rates, as_of: as_of} when is_map(rates) and map_size(rates) > 0 ->
        %{rates: normalize_rates(rates), as_of: as_of}

      _ ->
        %{rates: @fallback_usd_rates, as_of: nil}
    end
  end

  def convert(amount, from_currency, to_currency, rates_map \\ nil)

  def convert(amount, curr, curr, _rates_map), do: to_float(amount)

  def convert(amount, from_curr, to_curr, rates_map) do
    rates = rates_map || latest_rates().rates
    val = to_float(amount)
    from_key = String.upcase(to_string(from_curr || "USD"))
    to_key = String.upcase(to_string(to_curr || "USD"))

    with r_from when is_number(r_from) and r_from > 0 <- Map.get(rates, from_key),
         r_to when is_number(r_to) and r_to > 0 <- Map.get(rates, to_key) do
      Float.round(val / r_from * r_to, 2)
    else
      _ -> Float.round(val, 2)
    end
  end

  defp normalize_rates(map) do
    Map.new(map, fn {k, v} -> {String.upcase(to_string(k)), to_float(v)} end)
  end

  defp to_float(%Decimal{} = d), do: Decimal.to_float(d)
  defp to_float(n) when is_integer(n), do: n * 1.0
  defp to_float(n) when is_float(n), do: n

  defp to_float(s) when is_binary(s) do
    case Float.parse(s) do
      {n, _} -> n
      :error -> 0.0
    end
  end

  defp to_float(_), do: 0.0
end
