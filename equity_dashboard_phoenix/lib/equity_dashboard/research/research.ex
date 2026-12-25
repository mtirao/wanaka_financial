defmodule EquityDashboard.Research do
  @moduledoc """
  Persistence and lookup for persisted AI equity research memos
  (`equity_research_reports`).
  """
  import Ecto.Query

  alias EquityDashboard.{Events, Repo}
  alias EquityDashboard.Research.ResearchReport

  @valid_actions ~w(strong_buy buy hold trim sell)
  @valid_convictions ~w(high medium low)

  def list_reports_for_ticker(user_id, ticker, limit \\ 10)
      when is_binary(user_id) and is_binary(ticker) do
    up = ticker |> String.trim() |> String.upcase()

    Repo.all(
      from r in ResearchReport,
        where: r.user_id == ^user_id and fragment("upper(?)", r.ticker) == ^up,
        order_by: [desc: r.created_at],
        limit: ^limit
    )
  end

  def latest_reports_by_ticker(user_id) when is_binary(user_id) do
    Repo.all(
      from r in ResearchReport,
        where: r.user_id == ^user_id,
        order_by: [desc: r.created_at]
    )
    |> Enum.reduce(%{}, fn r, acc ->
      Map.put_new(acc, String.upcase(String.trim(r.ticker)), r)
    end)
  end

  def save_report(user_id, attrs) when is_binary(user_id) and is_map(attrs) do
    action = normalize_enum(attrs[:action] || attrs["action"], @valid_actions, "hold")
    conviction = normalize_enum(attrs[:conviction] || attrs["conviction"], @valid_convictions, "medium")
    now = DateTime.utc_now()

    row = %ResearchReport{
      id: Ecto.UUID.generate(),
      user_id: user_id,
      ticker: (attrs[:ticker] || attrs["ticker"]) |> String.trim() |> String.upcase(),
      company_name: attrs[:company_name] || attrs["company_name"],
      provider: attrs[:provider] || attrs["provider"] || "anthropic",
      model: attrs[:model] || attrs["model"] || "unknown",
      action: action,
      conviction: conviction,
      current_price: to_opt_decimal(attrs[:current_price] || attrs["current_price"]),
      fair_value_low: to_opt_decimal(attrs[:fair_value_low] || attrs["fair_value_low"]),
      fair_value_high: to_opt_decimal(attrs[:fair_value_high] || attrs["fair_value_high"]),
      currency: attrs[:currency] || attrs["currency"],
      summary: attrs[:summary] || attrs["summary"] || "",
      report_json: attrs[:report_json] || attrs["report_json"] || %{},
      created_at: now
    }

    saved = Repo.insert!(row)
    Events.broadcast(user_id, :research_saved)
    {:ok, saved}
  end

  defp normalize_enum(val, allowed, fallback) when is_binary(val) do
    norm = val |> String.trim() |> String.downcase()
    if norm in allowed, do: norm, else: fallback
  end

  defp normalize_enum(_, _, fallback), do: fallback

  defp to_opt_decimal(nil), do: nil
  defp to_opt_decimal(%Decimal{} = d), do: Decimal.round(d, 4)
  defp to_opt_decimal(n) when is_integer(n), do: Decimal.new(n)
  defp to_opt_decimal(n) when is_float(n), do: n |> Decimal.from_float() |> Decimal.round(4)
  defp to_opt_decimal(_), do: nil
end
