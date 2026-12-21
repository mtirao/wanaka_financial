defmodule PersonalFinancial.Shopping.Pricing do
  @moduledoc """
  Pure pricing resolution, weight-unit normalization, and cross-store
  cheapest-price comparison ported 1:1 from `ShoppingPricing.hs`.
  """

  alias PersonalFinancial.Fx.Math, as: FxMath
  alias PersonalFinancial.JsonNumber

  def weight_unit?("unit"), do: false
  def weight_unit?(_), do: true

  def to_kg_factor("unit"), do: nil
  def to_kg_factor("kg"), do: 1.0
  def to_kg_factor("g"), do: 0.001
  def to_kg_factor("lb"), do: 0.45359237
  def to_kg_factor("oz"), do: 0.028349523125
  def to_kg_factor(_), do: nil

  def round2_dec(%Decimal{} = d), do: Decimal.round(d, 2)
  def round4_dec(%Decimal{} = d), do: Decimal.round(d, 4)

  @doc """
  Derives the missing price field from `qty` when only one of `unit_price` or
  `total_price` is provided (`unit_price` rounded to 4 decimals, `total_price` to 2).
  """
  def resolve_item_prices(%Decimal{} = qty, unit_price, total_price) do
    if Decimal.compare(qty, 0) != :gt do
      {unit_price, total_price}
    else
      case {unit_price, total_price} do
        {%Decimal{} = u, %Decimal{} = t} ->
          {round4_dec(u), round2_dec(t)}

        {%Decimal{} = u, nil} ->
          {round4_dec(u), round2_dec(Decimal.mult(u, qty))}

        {nil, %Decimal{} = t} ->
          u = Decimal.div(t, qty)
          {round4_dec(u), round2_dec(t)}

        {nil, nil} ->
          {nil, nil}
      end
    end
  end

  def normalize_unit_price(unit, unit_price_float) do
    case to_kg_factor(unit) do
      nil -> {"unit", round2(unit_price_float)}
      kg_per_unit -> {"kg", round2(unit_price_float / kg_per_unit)}
    end
  end

  def compare_product_prices(target_currency, fx_rates, prod_dto, rows) do
    {valid_obs, missing_set} =
      Enum.reduce(rows, {[], MapSet.new()}, fn {store, list, item}, {acc_obs, acc_missing} ->
        if list.status == "completed" and item.purchased and not is_nil(item.unit_price) do
          case FxMath.to_base(fx_rates, list.currency) do
            nil ->
              {acc_obs, MapSet.put(acc_missing, list.currency)}

            factor ->
              unit = item.unit || prod_dto.defaultUnit
              up = item.unit_price
              tp = item.total_price || round2_dec(Decimal.mult(up, item.quantity))
              converted_up = Decimal.to_float(up) * factor
              {n_unit, n_price} = normalize_unit_price(unit, converted_up)

              obs = %{
                shoppingListId: list.id,
                date: Date.to_iso8601(list.shopping_date),
                unit: unit,
                quantity: JsonNumber.encode(item.quantity),
                unitPrice: JsonNumber.encode(up),
                totalPrice: JsonNumber.encode(tp),
                currency: list.currency,
                normalizedUnitPrice: n_price
              }

              raw = %{
                store: store_to_dto(store),
                obs: obs,
                date_struct: list.shopping_date,
                unit: unit,
                unit_price: up,
                currency: list.currency,
                norm_unit: n_unit,
                norm_price: n_price,
                created_at: item.created_at
              }

              {[raw | acc_obs], acc_missing}
          end
        else
          {acc_obs, acc_missing}
        end
      end)

    valid_obs = Enum.reverse(valid_obs)

    canonical_unit =
      case valid_obs do
        [first | _] -> first.norm_unit
        [] -> if(weight_unit?(prod_dto.defaultUnit), do: "kg", else: "unit")
      end

    summaries =
      valid_obs
      |> Enum.group_by(& &1.store.id)
      |> Map.values()
      |> Enum.map(fn group ->
        sorted =
          Enum.sort(group, fn r1, r2 ->
            case Date.compare(r1.date_struct, r2.date_struct) do
              :gt -> true
              :lt -> false
              :eq -> DateTime.compare(r1.created_at, r2.created_at) != :lt
            end
          end)

        latest = hd(sorted)
        prices = Enum.map(sorted, & &1.norm_price)
        cnt = length(sorted)
        avg_price = round2(Enum.sum(prices) / cnt)

        %{
          store: latest.store,
          latestNormalizedPrice: latest.norm_price,
          minNormalizedPrice: Enum.min(prices),
          avgNormalizedPrice: avg_price,
          observationCount: cnt,
          lastPurchasedAt: Date.to_iso8601(latest.date_struct),
          latestUnit: latest.unit,
          latestUnitPrice: JsonNumber.encode(latest.unit_price),
          latestCurrency: latest.currency,
          observations: Enum.map(sorted, & &1.obs)
        }
      end)
      |> Enum.sort_by(fn s -> {s.latestNormalizedPrice, s.store.name} end)

    %{
      product: prod_dto,
      currency: target_currency,
      normalizedUnit: canonical_unit,
      cheapestStoreId: case summaries do
        [first | _] -> first.store.id
        [] -> nil
      end,
      stores: summaries,
      missingRates: missing_set |> MapSet.to_list() |> Enum.sort(),
      fx: %{
        asOf: Date.to_iso8601(fx_rates.as_of),
        source: fx_rates.source
      }
    }
  end

  defp store_to_dto(s) do
    %{
      id: s.id,
      name: s.name,
      address: s.address,
      latitude: s.latitude,
      longitude: s.longitude,
      createdAt: DateTime.to_iso8601(s.created_at),
      updatedAt: DateTime.to_iso8601(s.updated_at)
    }
  end

  defp round2(x), do: Float.round(x * 1.0, 2)
end
