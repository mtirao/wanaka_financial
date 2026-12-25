defmodule EquityDashboardWeb.Format do
  @moduledoc """
  Shared display formatters for currency, quantities, percentages, dates, and
  AI action / risk-tier badges.
  """

  @supported_currencies ~w(USD EUR GBP CHF CAD AUD JPY ARS BRL MXN)

  @currency_symbols %{
    "USD" => "$",
    "EUR" => "€",
    "GBP" => "£",
    "CHF" => "CHF ",
    "CAD" => "CA$",
    "AUD" => "A$",
    "JPY" => "¥",
    "ARS" => "ARS ",
    "BRL" => "R$",
    "MXN" => "MX$"
  }

  def supported_currencies, do: @supported_currencies

  def format_money(nil, _currency), do: "—"

  def format_money(val, currency) do
    num = to_float(val)
    sign = if num < 0, do: "-", else: ""
    abs_num = abs(num)
    sym = Map.get(@currency_symbols, String.upcase(to_string(currency || "USD")), "#{currency} ")
    decimals = if currency == "JPY", do: 0, else: 2
    formatted = format_thousands(:erlang.float_to_binary(abs_num * 1.0, decimals: decimals))
    "#{sign}#{sym}#{formatted}"
  end

  def format_signed_money(nil, _currency), do: "—"

  def format_signed_money(val, currency) do
    num = to_float(val)
    prefix = if num > 0, do: "+", else: ""
    prefix <> format_money(num, currency)
  end

  def format_qty(nil), do: "—"

  def format_qty(%Decimal{} = d) do
    d |> Decimal.normalize() |> Decimal.to_string(:normal)
  end

  def format_qty(n) when is_number(n) do
    n |> Decimal.from_float() |> Decimal.round(4) |> Decimal.normalize() |> Decimal.to_string(:normal)
  rescue
    _ -> to_string(n)
  end

  def format_pct(nil), do: "—"

  def format_pct(val) do
    num = to_float(val)
    sign = if num > 0, do: "+", else: ""
    "#{sign}#{:erlang.float_to_binary(num * 1.0, decimals: 1)}%"
  end

  def format_date(nil), do: "—"
  def format_date(%Date{} = d), do: Calendar.strftime(d, "%b %-d, %Y")
  def format_date(%DateTime{} = dt), do: Calendar.strftime(dt, "%b %-d, %Y")

  def format_date(iso) when is_binary(iso) do
    case Date.from_iso8601(String.slice(iso, 0, 10)) do
      {:ok, d} -> Calendar.strftime(d, "%b %-d, %Y")
      _ -> iso
    end
  end

  def display_name(%{first_name: f, last_name: l}, fallback) when is_binary(f) do
    joined = [f, l] |> Enum.map(&String.trim(&1 || "")) |> Enum.reject(&(&1 == "")) |> Enum.join(" ")
    if joined == "", do: handle_of(fallback), else: joined
  end

  def display_name(_, fallback), do: handle_of(fallback)

  def initials_of(name) when is_binary(name) do
    parts = name |> String.trim() |> String.split(~r/\s+/, trim: true)

    case parts do
      [a, b | _] -> String.upcase(String.first(a) <> String.first(b))
      [a] -> String.upcase(String.slice(a, 0, 2))
      _ -> "W"
    end
  end

  def initials_of(_), do: "W"

  def action_label("strong_buy"), do: "Strong Buy"
  def action_label("buy"), do: "Buy"
  def action_label("hold"), do: "Hold"
  def action_label("trim"), do: "Trim"
  def action_label("sell"), do: "Sell"
  def action_label(other), do: String.capitalize(to_string(other || "Hold"))

  def action_badge_class("strong_buy"),
    do: "bg-emerald-600 text-white"

  def action_badge_class("buy"),
    do: "bg-emerald-50 text-emerald-700 ring-1 ring-inset ring-emerald-200 dark:bg-emerald-500/15 dark:text-emerald-300 dark:ring-emerald-500/30"

  def action_badge_class("hold"),
    do: "bg-slate-100 text-slate-700 ring-1 ring-inset ring-slate-200 dark:bg-slate-800 dark:text-slate-300 dark:ring-slate-700"

  def action_badge_class("trim"),
    do: "bg-amber-50 text-amber-700 ring-1 ring-inset ring-amber-200 dark:bg-amber-500/15 dark:text-amber-300 dark:ring-amber-500/30"

  def action_badge_class("sell"),
    do: "bg-rose-50 text-rose-700 ring-1 ring-inset ring-rose-200 dark:bg-rose-500/15 dark:text-rose-300 dark:ring-rose-500/30"

  def action_badge_class(_),
    do: "bg-slate-100 text-slate-700 dark:bg-slate-800 dark:text-slate-300"

  def tier_label("conservative"), do: "Conservative"
  def tier_label("moderate"), do: "Moderate"
  def tier_label("balanced"), do: "Balanced"
  def tier_label("growth"), do: "Growth"
  def tier_label("aggressive"), do: "Aggressive"
  def tier_label(other), do: String.capitalize(to_string(other || ""))

  def to_float(%Decimal{} = d), do: Decimal.to_float(d)
  def to_float(n) when is_integer(n), do: n * 1.0
  def to_float(n) when is_float(n), do: n

  def to_float(s) when is_binary(s) do
    case Float.parse(s) do
      {n, _} -> n
      :error -> 0.0
    end
  end

  def to_float(_), do: 0.0

  defp handle_of(username) when is_binary(username) do
    case String.split(username, "@") do
      [local, _] when local != "" -> local
      _ -> username
    end
  end

  defp handle_of(_), do: "Investor"

  defp format_thousands(str) do
    case String.split(str, ".") do
      [int_part, dec_part] -> add_commas(int_part) <> "." <> dec_part
      [int_part] -> add_commas(int_part)
    end
  end

  defp add_commas(str) do
    str
    |> String.reverse()
    |> String.graphemes()
    |> Enum.chunk_every(3)
    |> Enum.map_join(",", &Enum.join/1)
    |> String.reverse()
  end
end
