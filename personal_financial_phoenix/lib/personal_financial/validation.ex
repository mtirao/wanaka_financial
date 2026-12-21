defmodule PersonalFinancial.Validation do
  @moduledoc """
  Shared request business-rule validation helpers matching `Validation.hs`.

  Accumulates `{field, message}` failures and returns `:ok` or
  `{:error, :validation, %{field => message}}` (rendered as `422 VALIDATION_FAILED`).
  """

  alias PersonalFinancial.JsonNumber

  @type check_result :: nil | {String.t(), String.t()}

  @spec check(boolean(), String.t(), String.t()) :: check_result()
  def check(true, _field, _message), do: nil
  def check(false, field, message), do: {field, message}

  @spec run_checks([check_result()]) :: :ok | {:error, :validation, %{String.t() => String.t()}}
  def run_checks(checks) do
    failures =
      checks
      |> Enum.reject(&is_nil/1)
      |> Enum.reduce(%{}, fn {field, msg}, acc -> Map.put_new(acc, field, msg) end)

    if map_size(failures) == 0 do
      :ok
    else
      {:error, :validation, failures}
    end
  end

  def require_text(field, max_len, value) when is_binary(value) do
    len = value |> String.trim() |> String.length()
    check(len >= 1 and len <= max_len, field, "Must be 1 to #{max_len} characters")
  end

  def require_text(field, max_len, _), do: {field, "Must be 1 to #{max_len} characters"}

  def optional_text(_field, _max_len, nil), do: nil

  def optional_text(field, max_len, value) when is_binary(value) do
    len = value |> String.trim() |> String.length()
    check(len <= max_len, field, "Must be at most #{max_len} characters")
  end

  def optional_text(field, max_len, _), do: {field, "Must be at most #{max_len} characters"}

  def email_address(field, raw) when is_binary(raw) do
    s = String.trim(raw)
    len = String.length(s)
    check(len >= 5 and len <= 120 and valid_email?(s), field, "Enter a valid email address")
  end

  def email_address(field, _), do: {field, "Enter a valid email address"}

  def valid_email?(s) when is_binary(s) do
    case String.split(s, "@") do
      [local_part, domain_part] ->
        local_part != "" and
          domain_part != "" and
          String.contains?(domain_part, ".") and
          not String.starts_with?(domain_part, ".") and
          not String.ends_with?(domain_part, ".") and
          not Regex.match?(~r/[\x00-\x20]/, s)

      _ ->
        false
    end
  end

  def password_field(field, value) when is_binary(value) do
    len = String.length(value)
    check(len >= 8 and len <= 128, field, "Must be between 8 and 128 characters")
  end

  def password_field(field, _), do: {field, "Must be between 8 and 128 characters"}

  def currency_code(field, value) when is_binary(value) do
    check(
      Regex.match?(~r/^[A-Z]{3}$/, value),
      field,
      "Must be a 3-letter uppercase currency code (e.g. USD)"
    )
  end

  def currency_code(field, _), do: {field, "Must be a 3-letter uppercase currency code (e.g. USD)"}

  def money_checks(field, %Decimal{} = amount) do
    max_amount = Decimal.new("1000000000000000")

    [
      check(
        Decimal.compare(amount, 0) != :lt and Decimal.compare(amount, max_amount) != :gt,
        field,
        "Must be between 0 and 1,000,000,000,000,000"
      ),
      check(JsonNumber.max_scale?(amount, 2), field, "Use at most 2 decimal places")
    ]
  end

  def one_of(field, allowed, value) when is_list(allowed) and is_binary(value) do
    check(value in allowed, field, "Must be one of: #{Enum.join(allowed, ", ")}")
  end

  def one_of(field, allowed, _) do
    {field, "Must be one of: #{Enum.join(allowed, ", ")}"}
  end

  @doc """
  Calendar date not after today (+1 day slack for client timezones ahead of UTC).
  """
  def not_future(%Date{} = today, field, %Date{} = day) do
    max_day = Date.add(today, 1)
    check(Date.compare(day, max_day) != :gt, field, "Can't be in the future")
  end

  def normalize_optional(nil), do: nil

  def normalize_optional(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  def normalize_optional(_), do: nil

  def parse_iso_date(raw) when is_binary(raw) do
    case Date.from_iso8601(String.trim(raw)) do
      {:ok, day} -> {:ok, day}
      {:error, _} -> :error
    end
  end

  def parse_iso_date(_), do: :error

  def parse_uuid(raw) when is_binary(raw) do
    case Ecto.UUID.cast(String.trim(raw)) do
      {:ok, uuid} -> {:ok, uuid}
      :error -> {:error, 400, "INVALID_PATH_PARAMETER", "A path or query parameter is invalid.", %{reason: "invalid UUID"}}
    end
  end

  def parse_uuid(_), do: {:error, 400, "INVALID_PATH_PARAMETER", "A path or query parameter is invalid.", %{reason: "invalid UUID"}}
end
