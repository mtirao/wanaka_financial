defmodule PersonalFinancial.JsonNumber do
  @moduledoc """
  Encodes `Decimal` values as exact unquoted JSON numbers (matching the OpenAPI
  `type: number` contract consumed by Swift, Kotlin, and React clients) without
  introducing floating-point rounding drift.
  """

  @spec encode(Decimal.t() | number() | nil) :: Jason.Fragment.t() | number() | nil
  def encode(nil), do: nil

  def encode(%Decimal{} = dec) do
    dec
    |> Decimal.normalize()
    |> Decimal.to_string(:normal)
    |> Jason.Fragment.new()
  end

  def encode(n) when is_integer(n) or is_float(n), do: n

  @doc """
  Parses an incoming JSON number (integer or float) or numeric string into a
  `Decimal`, rejecting booleans, maps, lists, and non-finite values.
  """
  @spec parse(term()) :: {:ok, Decimal.t()} | :error
  def parse(%Decimal{} = d), do: {:ok, d}
  def parse(n) when is_integer(n), do: {:ok, Decimal.new(n)}
  def parse(n) when is_float(n), do: {:ok, Decimal.from_float(n)}

  def parse(s) when is_binary(s) do
    case Decimal.parse(String.trim(s)) do
      {d, ""} -> {:ok, d}
      _ -> :error
    end
  end

  def parse(_), do: :error

  @doc """
  Returns true if `dec` has at most `max_places` decimal digits after normalization.
  """
  @spec max_scale?(Decimal.t(), non_neg_integer()) :: boolean()
  def max_scale?(%Decimal{} = dec, max_places) do
    normalized = Decimal.normalize(dec)
    normalized.exp >= -max_places
  end
end
