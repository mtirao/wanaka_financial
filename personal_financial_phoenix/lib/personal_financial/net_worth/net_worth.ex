defmodule PersonalFinancial.NetWorth do
  @moduledoc """
  Net-worth aggregation engine ported 1:1 from `domain/NetWorth.hs` and
  `NetWorthController.hs`.
  """

  alias PersonalFinancial.{Expenses, Holdings}
  alias PersonalFinancial.Fx.{Cache, Math}

  def get_summary(user_id, currency \\ "USD") do
    assets = Holdings.list_asset_rows(user_id)
    valuations = Holdings.list_valuation_rows_of_user(user_id)
    expenses = Expenses.list_expense_rows(user_id)
    dates = Enum.map(valuations, & &1.valued_at) ++ Enum.map(expenses, & &1.date)
    fx_hist = Cache.get_fx_history(currency, dates)
    summarize_with_history(currency, fx_hist, assets, valuations, expenses)
  end

  def summarize(currency, fx_rates, assets, valuations, expenses) do
    summarize_with_history(currency, Math.constant_history(fx_rates), assets, valuations, expenses)
  end

  def summarize_with_history(currency, fx_hist, assets, valuations, expenses) do
    by_asset = Enum.group_by(valuations, & &1.asset_id)

    {items, missing_asset_currencies} =
      Enum.reduce(assets, {[], MapSet.new()}, fn a, {acc_items, acc_missing} ->
        case Math.to_base(fx_hist.current_rates, a.currency) do
          nil ->
            {acc_items, MapSet.put(acc_missing, a.currency)}

          factor ->
            vals =
              by_asset
              |> Map.get(a.id, [])
              |> Enum.sort(fn v1, v2 ->
                case Date.compare(v1.valued_at, v2.valued_at) do
                  :gt -> true
                  :lt -> false
                  :eq -> DateTime.compare(v1.created_at, v2.created_at) != :lt
                end
              end)

            qty =
              if a.category == "equity" and not is_nil(a.quantity) do
                Decimal.to_float(a.quantity)
              else
                1.0
              end

            item = %{
              kind: a.kind,
              category: a.category,
              currency: a.currency,
              current_factor: factor,
              history: Enum.map(vals, fn v -> {v.valued_at, Decimal.to_float(v.value) * qty} end)
            }

            {[item | acc_items], acc_missing}
        end
      end)

    items = Enum.reverse(items)

    {valid_expenses, missing_exp_currencies} =
      Enum.reduce(expenses, {[], missing_asset_currencies}, fn e, {acc_exps, acc_missing} ->
        case Math.to_base_on(fx_hist, e.date, e.currency) do
          nil ->
            {acc_exps, MapSet.put(acc_missing, e.currency)}

          factor ->
            {[{e.date, Decimal.to_float(e.amount) * factor} | acc_exps], acc_missing}
        end
      end)

    current_value = fn item ->
      case item.history do
        [{_d, v} | _] -> v * item.current_factor
        [] -> 0.0
      end
    end

    {assets_total, debts_total} = split_sum(items, current_value)
    expenses_total = Enum.reduce(valid_expenses, 0.0, fn {_d, amt}, acc -> acc + amt end)

    by_category =
      items
      |> Enum.group_by(& &1.category)
      |> Enum.map(fn {cat, group} ->
        first = hd(group)
        total = Enum.reduce(group, 0.0, fn i, acc -> acc + current_value.(i) end)

        %{
          kind: first.kind,
          category: cat,
          value: round2(total),
          count: length(group)
        }
      end)
      |> Enum.sort_by(& &1.value, :desc)

    dates =
      (Enum.flat_map(items, fn i -> Enum.map(i.history, &elem(&1, 0)) end) ++
         Enum.map(valid_expenses, &elem(&1, 0)))
      |> Enum.uniq()
      |> Enum.sort(Date)

    history =
      Enum.map(dates, fn d ->
        {a, l} =
          split_sum(items, fn i ->
            factor = Math.to_base_on(fx_hist, d, i.currency) || i.current_factor
            value_on(d, i) * factor
          end)

        e =
          Enum.reduce(valid_expenses, 0.0, fn {day, amt}, acc ->
            if Date.compare(day, d) != :gt, do: acc + amt, else: acc
          end)

        %{
          date: Date.to_iso8601(d),
          assets: round2(a),
          liabilities: round2(l),
          expenses: round2(e),
          netWorth: round2(a - l - e)
        }
      end)

    %{
      currency: currency,
      asOf: if(dates == [], do: nil, else: Date.to_iso8601(List.last(dates))),
      totalAssets: round2(assets_total),
      totalLiabilities: round2(debts_total),
      totalExpenses: round2(expenses_total),
      netWorth: round2(assets_total - debts_total - expenses_total),
      assetCount: Enum.count(items, &(&1.kind == "asset")),
      liabilityCount: Enum.count(items, &(&1.kind == "liability")),
      expenseCount: length(valid_expenses),
      byCategory: by_category,
      history: history,
      missingRates: missing_exp_currencies |> MapSet.to_list() |> Enum.sort(),
      fx: %{
        asOf: Date.to_iso8601(fx_hist.current_rates.as_of),
        source: fx_hist.current_rates.source
      }
    }
  end

  defp split_sum(items, value_fn) do
    Enum.reduce(items, {0.0, 0.0}, fn item, {a, l} ->
      v = value_fn.(item)
      if item.kind == "liability", do: {a, l + v}, else: {a + v, l}
    end)
  end

  defp value_on(d, %{history: hist}) do
    case Enum.find(hist, fn {day, _v} -> Date.compare(day, d) != :gt end) do
      {_day, v} -> v
      nil -> 0.0
    end
  end

  defp round2(x), do: Float.round(x * 1.0, 2)
end
