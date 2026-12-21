defmodule PersonalFinancial.Fx.Math do
  @moduledoc """
  Pure exchange-rate math, snapshot re-basing, historical rate lookup, and
  offline fallback rates — ported 1:1 from `domain/Fx.hs`.
  """

  @sample_source "Sample rates (not market data)"
  @fallback_source "Fallback sample rates (offline)"

  @fallback_per_usd %{
    "USD" => 1.0,
    "EUR" => 0.92,
    "GBP" => 0.79,
    "ARS" => 1050.0,
    "BRL" => 5.4,
    "MXN" => 18.5,
    "CAD" => 1.38,
    "AUD" => 1.52,
    "CHF" => 0.88,
    "JPY" => 150.0
  }

  def sample_source, do: @sample_source
  def fallback_source, do: @fallback_source
  def fallback_per_usd, do: @fallback_per_usd

  @doc """
  Normalizes provider rate keys to 3-letter uppercase ASCII codes and drops
  non-positive or non-numeric entries. Ensures `"USD" => 1.0` when non-empty.
  """
  def sanitize_per_usd_rates(raw) when is_map(raw) do
    cleaned =
      Enum.reduce(raw, %{}, fn {k, v}, acc ->
        code = k |> to_string() |> String.trim() |> String.upcase()

        if iso3?(code) and positive_number?(v) do
          Map.put(acc, code, v * 1.0)
        else
          acc
        end
      end)

    if map_size(cleaned) == 0 do
      %{}
    else
      Map.put(cleaned, "USD", 1.0)
    end
  end

  def sanitize_per_usd_rates(_), do: %{}

  @doc """
  Re-bases a USD-anchored snapshot `%{as_of, source, per_usd_rates}` to `base`.
  An unknown base yields empty `rates: %{}`.
  """
  def rebase_snapshot(base, %{as_of: as_of, source: source, per_usd_rates: per_usd}) do
    valid =
      per_usd
      |> Enum.filter(fn {_k, v} -> positive_number?(v) end)
      |> Map.new(fn {k, v} -> {k, v * 1.0} end)

    rebased =
      case Map.fetch(valid, base) do
        :error ->
          %{}

        {:ok, base_rate} ->
          valid
          |> Map.new(fn {k, r} -> {k, r / base_rate} end)
          |> Map.put(base, 1.0)
      end

    %{
      base: base,
      as_of: as_of,
      source: source,
      rates: rebased
    }
  end

  def rates_for(base, %Date{} = today) do
    rebase_snapshot(base, %{
      as_of: today,
      source: @sample_source,
      per_usd_rates: @fallback_per_usd
    })
  end

  @doc """
  Factor converting 1 unit of `from` into `fx.base`, if known.
  """
  def to_base(%{base: base}, from) when from == base, do: 1.0

  def to_base(%{rates: rates}, from) do
    case Map.fetch(rates, from) do
      {:ok, r} when is_number(r) and r > 0 -> 1.0 / r
      _ -> nil
    end
  end

  def constant_history(fx) do
    %{
      current_rates: fx,
      snapshots: [{fx.as_of, fx}]
    }
  end

  @doc """
  Re-bases a current snapshot and all persisted historical snapshots to `base`,
  sorted ascending by date for closest-on-or-before lookup.
  """
  def build_fx_history(base, current_snap, hist_snaps) do
    current_fx = rebase_snapshot(base, current_snap)

    snap_map =
      hist_snaps
      |> Enum.reduce(%{}, fn s, acc -> Map.put(acc, s.as_of, rebase_snapshot(base, s)) end)
      |> Map.put(current_snap.as_of, current_fx)

    sorted =
      snap_map
      |> Enum.sort_by(fn {day, _} -> day end, Date)

    %{
      current_rates: current_fx,
      snapshots: sorted
    }
  end

  @doc """
  Closest historical FxRates on or before `day`, falling back to earliest
  recorded snapshot and finally `current_rates`.
  """
  def lookup_fx_on(%{snapshots: [], current_rates: current}, _day), do: current

  def lookup_fx_on(%{snapshots: [{_first_day, earliest} | _] = snaps}, %Date{} = day) do
    snaps
    |> Enum.take_while(fn {d, _} -> Date.compare(d, day) != :gt end)
    |> List.last()
    |> case do
      {_d, fx} -> fx
      nil -> earliest
    end
  end

  @doc """
  Conversion factor from `from` into the history's base currency on `day`,
  falling back per-currency to `current_rates`.
  """
  def to_base_on(hist, %Date{} = day, from) do
    to_base(lookup_fx_on(hist, day), from) || to_base(hist.current_rates, from)
  end

  def to_dto(%{base: base, as_of: as_of, source: source, rates: rates}) do
    %{
      base: base,
      asOf: Date.to_iso8601(as_of),
      source: source,
      rates: rates
    }
  end

  defp iso3?(s), do: Regex.match?(~r/^[A-Z]{3}$/, s)
  defp positive_number?(v) when is_integer(v), do: v > 0
  defp positive_number?(v) when is_float(v), do: v > 0.0
  defp positive_number?(_), do: false
end
