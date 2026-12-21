defmodule PersonalFinancialWeb.Format do
  @moduledoc """
  Shared UI formatting helpers for currencies, percentages, dates, categories,
  and user display names.
  """

  @supported_currencies ~w(USD EUR GBP ARS BRL MXN CAD AUD CHF JPY)

  @category_labels %{
    # Asset categories
    "cash" => "Cash",
    "bank_account" => "Bank account",
    "equity" => "Stocks & equity",
    "crypto" => "Crypto",
    "retirement" => "Retirement",
    "real_estate" => "Real estate",
    "vehicle" => "Vehicle",
    # Debt categories
    "mortgage" => "Mortgage",
    "car_loan" => "Car loan",
    "personal_loan" => "Personal loan",
    "credit_card" => "Credit card",
    "student_loan" => "Student loan",
    "other_debt" => "Other debt",
    # Expense categories
    "groceries" => "Supermarket",
    "dining" => "Eating out",
    "transportation" => "Transportation",
    "entertainment" => "Entertainment",
    "fitness" => "Gym & sports",
    "housing" => "Rent & home",
    "utilities" => "Bills & utilities",
    "health" => "Health",
    "shopping" => "Shopping",
    "education" => "Education",
    "travel" => "Travel",
    "other" => "Other"
  }

  @category_emojis %{
    "groceries" => "🛒",
    "dining" => "🍽️",
    "transportation" => "🚗",
    "entertainment" => "🎬",
    "fitness" => "🏋️",
    "housing" => "🏠",
    "utilities" => "💡",
    "health" => "🩺",
    "shopping" => "🛍️",
    "education" => "📚",
    "travel" => "✈️",
    "other" => "📦"
  }

  def supported_currencies, do: @supported_currencies
  def category_label(cat), do: Map.get(@category_labels, cat, String.capitalize(cat || "other"))
  def category_emoji(cat), do: Map.get(@category_emojis, cat, "📦")

  def display_name(nil, username), do: fallback_name(username)

  def display_name(%{first_name: f, last_name: l}, username) do
    full = "#{String.trim(f || "")} #{String.trim(l || "")}" |> String.trim()
    if full != "", do: full, else: fallback_name(username)
  end

  defp fallback_name(nil), do: "Account"

  defp fallback_name(username) do
    case String.split(username, "@", parts: 2) do
      [local, _] when local != "" -> local
      _ -> username
    end
  end

  def initials_of(name) when is_binary(name) do
    name
    |> String.split(~r/[\s._-]+/, trim: true)
    |> Enum.take(2)
    |> Enum.map_join(&(&1 |> String.first() |> String.upcase()))
    |> case do
      "" -> "W"
      s -> s
    end
  end

  def initials_of(_), do: "W"

  def format_money(nil, _currency), do: "—"

  def format_money(%Decimal{} = dec, currency) do
    format_money(Decimal.to_float(dec), currency)
  end

  def format_money(%Jason.Fragment{encode: fun}, currency) when is_function(fun, 1) do
    case Float.parse(fun.(&Jason.encode!/1)) do
      {f, _} -> format_money(f, currency)
      _ -> "—"
    end
  end

  def format_money(amount, currency) when is_number(amount) do
    neg? = amount < 0
    abs_val = abs(amount * 1.0)
    formatted = :erlang.float_to_binary(abs_val, decimals: 2)
    [whole, frac] = String.split(formatted, ".")

    whole_grouped =
      whole
      |> String.reverse()
      |> String.replace(~r/(\d{3})(?=\d)/, "\\1,")
      |> String.reverse()

    sign = if neg?, do: "-", else: ""
    sym = currency_prefix(currency)
    "#{sign}#{sym}#{whole_grouped}.#{frac}"
  end

  def format_compact(amount, currency) when is_number(amount) do
    neg? = amount < 0
    abs_val = abs(amount * 1.0)
    sign = if neg?, do: "-", else: ""
    sym = currency_prefix(currency)

    cond do
      abs_val >= 1_000_000 -> "#{sign}#{sym}#{:erlang.float_to_binary(abs_val / 1_000_000, decimals: 1)}M"
      abs_val >= 1_000 -> "#{sign}#{sym}#{:erlang.float_to_binary(abs_val / 1_000, decimals: 1)}k"
      true -> "#{sign}#{sym}#{round(abs_val)}"
    end
  end

  defp currency_prefix("USD"), do: "$"
  defp currency_prefix("EUR"), do: "€"
  defp currency_prefix("GBP"), do: "£"
  defp currency_prefix("JPY"), do: "¥"
  defp currency_prefix(curr) when is_binary(curr) and curr != "", do: "#{curr} "
  defp currency_prefix(_), do: "$"

  def to_float(nil), do: 0.0
  def to_float(%Decimal{} = d), do: Decimal.to_float(d)
  def to_float(n) when is_number(n), do: n * 1.0

  def to_float(%Jason.Fragment{encode: fun}) when is_function(fun, 1) do
    case Float.parse(fun.(&Jason.encode!/1)) do
      {f, _} -> f
      _ -> 0.0
    end
  end

  def format_date(nil), do: "—"
  def format_date(%Date{} = d), do: Calendar.strftime(d, "%b %-d, %Y")

  def format_date(iso) when is_binary(iso) do
    case Date.from_iso8601(String.slice(iso, 0, 10)) do
      {:ok, d} -> format_date(d)
      _ -> iso
    end
  end

  def format_short_date(iso) when is_binary(iso) do
    case Date.from_iso8601(String.slice(iso, 0, 10)) do
      {:ok, d} -> Calendar.strftime(d, "%b %-d")
      _ -> iso
    end
  end

  def format_month_label(yyyy_mm) when is_binary(yyyy_mm) do
    case Date.from_iso8601("#{yyyy_mm}-01") do
      {:ok, d} -> Calendar.strftime(d, "%B %Y")
      _ -> yyyy_mm
    end
  end
end
