defmodule PersonalFinancial.Nudges.Analysis do
  @moduledoc """
  Predictive behavioral spending analysis ported 1:1 from `NudgeAnalysis.hs`.
  """

  alias PersonalFinancial.Fx.Math, as: FxMath
  alias PersonalFinancial.JsonNumber

  @default_impulsive_categories ~w(dining shopping entertainment)
  @min_expenses_for_analysis 5

  def default_impulsive_categories, do: @default_impulsive_categories
  def min_expenses_for_analysis, do: @min_expenses_for_analysis

  def analyze_spending(expenses, raw_cats, tz_offset_minutes, fx_rates, goal_name) do
    cond do
      length(expenses) < @min_expenses_for_analysis ->
        {:error, {:insufficient_expenses, length(expenses)}}

      true ->
        target_set =
          if raw_cats == [], do: MapSet.new(@default_impulsive_categories), else: MapSet.new(raw_cats)

        {grouped, missing_set} =
          Enum.reduce(expenses, {%{}, MapSet.new()}, fn e, {acc, missing} ->
            if MapSet.member?(target_set, e.category) do
              case FxMath.to_base(fx_rates, e.currency) do
                nil ->
                  {acc, MapSet.put(missing, e.currency)}

                factor ->
                  converted = Decimal.to_float(e.amount) * factor
                  {dow, hr} = resolve_local_window(tz_offset_minutes, e)
                  key = {dow, e.category, hr}
                  acc2 = Map.update(acc, key, {1, converted}, fn {c, s} -> {c + 1, s + converted} end)
                  {acc2, missing}
              end
            else
              {acc, missing}
            end
          end)

        if map_size(grouped) == 0 do
          {:error, :no_impulsive_pattern}
        else
          entries = Map.to_list(grouped)
          max_count = entries |> Enum.map(fn {_, {c, _}} -> c end) |> Enum.max() |> max(1)
          max_spent = entries |> Enum.map(fn {_, {_, s}} -> s end) |> Enum.max() |> max(1.0e-9)

          ranked_entries =
            entries
            |> Enum.map(fn {{dow, cat, hr}, {cnt, amt}} ->
              raw_score = cnt / max_count * 0.6 + amt / max_spent * 0.4
              score = round2_float(raw_score)
              avg_amt = amt / cnt

              cluster = %{
                day: day_of_week_name(dow),
                category: cat,
                hour: hr,
                transactionCount: cnt,
                totalSpent: JsonNumber.encode(round_money(amt)),
                averageSpent: JsonNumber.encode(round_money(avg_amt)),
                average_spent_dec: round_money(avg_amt),
                vulnerabilityScore: score
              }

              {{score, cnt, amt, dow, cat, hr}, cluster}
            end)
            |> Enum.sort(fn {{s1, c1, a1, d1, cat1, h1}, _}, {{s2, c2, a2, d2, cat2, h2}, _} ->
              cond do
                s1 != s2 -> s1 > s2
                c1 != c2 -> c1 > c2
                a1 != a2 -> a1 > a2
                d1 != d2 -> d1 < d2
                cat1 != cat2 -> cat1 < cat2
                true -> h1 <= h2
              end
            end)

          {{_, _, _, best_dow, _, _}, best_full} = hd(ranked_entries)
          trigger = trigger_before(best_dow, best_full.hour)

          top_clusters =
            ranked_entries
            |> Enum.take(5)
            |> Enum.map(fn {_, cl} -> Map.delete(cl, :average_spent_dec) end)

          {:ok,
           %{
             analyzed_count: length(expenses),
             top_cluster: best_full,
             top_clusters: top_clusters,
             trigger_time: trigger,
             suggested_message: build_message(best_full, fx_rates.base, goal_name),
             missing_rates: missing_set |> MapSet.to_list() |> Enum.sort()
           }}
        end
    end
  end

  def resolve_local_window(tz_offset_minutes, e) do
    case parse_spent_hour(e.spent_time) do
      {:ok, hr} ->
        {Date.day_of_week(e.date), hr}

      :error ->
        clamped = max(-720, min(840, tz_offset_minutes))
        shifted = DateTime.add(e.created_at, clamped * 60, :second)
        {Date.day_of_week(DateTime.to_date(shifted)), shifted.hour}
    end
  end

  def parse_spent_hour(raw) when is_binary(raw) do
    trimmed = String.trim(raw)

    case Regex.run(~r/^([01][0-9]|2[0-3]):([0-5][0-9])$/, trimmed) do
      [_, hh, _mm] -> {:ok, String.to_integer(hh)}
      _ -> :error
    end
  end

  def parse_spent_hour(_), do: :error

  def trigger_before(dow, peak_hour) when peak_hour <= 0 do
    %{day: day_of_week_name(previous_day_of_week(dow)), hour: 23, minute: 30}
  end

  def trigger_before(dow, peak_hour) do
    %{day: day_of_week_name(dow), hour: peak_hour - 1, minute: 30}
  end

  def day_of_week_name(1), do: "Monday"
  def day_of_week_name(2), do: "Tuesday"
  def day_of_week_name(3), do: "Wednesday"
  def day_of_week_name(4), do: "Thursday"
  def day_of_week_name(5), do: "Friday"
  def day_of_week_name(6), do: "Saturday"
  def day_of_week_name(7), do: "Sunday"

  def previous_day_of_week(1), do: 7
  def previous_day_of_week(n) when n in 2..7, do: n - 1

  def build_message(cluster, curr, goal_name) do
    tail =
      case goal_name do
        g when is_binary(g) ->
          s = String.trim(g)
          if s != "", do: " toward #{s}!", else: "!"

        _ ->
          "!"
      end

    "Heads up! #{cluster.day}s around #{pad2(cluster.hour)}:00 usually mean #{category_phrase(cluster.category)} spending. Skip it today and rescue ~#{format_estimate(curr, cluster.average_spent_dec)}#{tail}"
  end

  defp category_phrase("dining"), do: "dining out"
  defp category_phrase("groceries"), do: "supermarket"
  defp category_phrase("fitness"), do: "gym & sports"
  defp category_phrase("housing"), do: "rent & home"
  defp category_phrase("utilities"), do: "bills & utilities"
  defp category_phrase(other), do: other

  defp format_estimate(curr, %Decimal{} = dec) do
    cents = dec |> Decimal.mult(100) |> Decimal.round(0) |> Decimal.to_integer()
    whole = div(cents, 100)
    rem_cents = abs(rem(cents, 100))
    "#{curr} #{whole}.#{pad2(rem_cents)}"
  end

  defp pad2(n) when n < 10, do: "0#{n}"
  defp pad2(n), do: Integer.to_string(n)

  defp round2_float(x), do: Float.round(x * 1.0, 2)

  def round_money(x) when is_number(x) do
    x |> Float.round(2) |> Decimal.from_float() |> Decimal.round(2)
  end
end
