defmodule EquityDashboard.Validation do
  @moduledoc """
  Shared validation & parsing helpers matching Wanaka Personal Financial's
  exact domain constraints.
  """

  @currency_regex ~r/\A[A-Z]{3}\z/
  @ticker_regex ~r/\A[A-Za-z0-9._\-\^=]{1,32}\z/

  def normalize_optional(nil), do: nil

  def normalize_optional(val) when is_binary(val) do
    case String.trim(val) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  def normalize_ticker(raw) when is_binary(raw) do
    trimmed = raw |> String.trim() |> String.upcase()

    if Regex.match?(@ticker_regex, trimmed) do
      {:ok, trimmed}
    else
      {:error, "Enter a valid ticker symbol (e.g. AAPL, MSFT, SAN.MC)."}
    end
  end

  def normalize_ticker(_), do: {:error, "Ticker symbol is required."}

  def valid_currency?(code) when is_binary(code), do: Regex.match?(@currency_regex, String.trim(code))
  def valid_currency?(_), do: false

  def parse_iso_date(%Date{} = d), do: {:ok, d}

  def parse_iso_date(raw) when is_binary(raw) do
    case Date.from_iso8601(String.trim(raw)) do
      {:ok, d} -> {:ok, d}
      _ -> :error
    end
  end

  def parse_iso_date(_), do: :error

  def parse_decimal(%Decimal{} = d), do: {:ok, d}

  def parse_decimal(n) when is_integer(n), do: {:ok, Decimal.new(n)}
  def parse_decimal(n) when is_float(n), do: {:ok, Decimal.from_float(n)}

  def parse_decimal(raw) when is_binary(raw) do
    cleaned = raw |> String.trim() |> String.replace(",", ".")

    if cleaned == "" do
      :error
    else
      case Decimal.parse(cleaned) do
        {d, ""} -> {:ok, d}
        _ -> :error
      end
    end
  end

  def parse_decimal(_), do: :error

  def parse_uuid(raw) when is_binary(raw) do
    case Ecto.UUID.cast(String.trim(raw)) do
      {:ok, id} -> {:ok, id}
      :error -> :error
    end
  end

  def parse_uuid(_), do: :error
end
