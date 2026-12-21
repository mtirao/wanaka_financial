defmodule PersonalFinancialWeb.FallbackController do
  @moduledoc """
  Translates domain error tuples into the standard Wanaka JSON error envelope.
  """
  use Phoenix.Controller, formats: [:json]

  def call(conn, {:error, status, code, message}) when is_integer(status) do
    call(conn, {:error, status, code, message, nil})
  end

  def call(conn, {:error, status, code, message, details}) when is_integer(status) do
    conn
    |> put_status(status)
    |> json(%{
      errorCode: code,
      errorMessage: message,
      errorDetails: details
    })
  end

  def call(conn, {:error, :rate_limited, message, retry_after}) do
    retry = max(1, retry_after)

    conn
    |> put_resp_header("retry-after", Integer.to_string(retry))
    |> put_status(429)
    |> json(%{
      errorCode: "RATE_LIMITED",
      errorMessage: message,
      errorDetails: %{retryAfterSeconds: retry}
    })
  end

  def call(conn, {:error, :validation, fields}) when is_map(fields) do
    conn
    |> put_status(422)
    |> json(%{
      errorCode: "VALIDATION_FAILED",
      errorMessage: "Some fields are invalid.",
      errorDetails: %{fields: fields}
    })
  end

  def call(conn, {:error, %Ecto.Changeset{} = changeset}) do
    fields =
      Ecto.Changeset.traverse_errors(changeset, fn {msg, opts} ->
        Regex.replace(~r"%{(\w+)}", msg, fn _, key ->
          opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
        end)
      end)
      |> Map.new(fn {k, v} -> {to_string(k), List.first(v) || "is invalid"} end)

    call(conn, {:error, :validation, fields})
  end

  def call(conn, {:error, :bad_request, reason}) do
    conn
    |> put_status(400)
    |> json(%{
      errorCode: "INVALID_REQUEST_BODY",
      errorMessage: "The request body could not be parsed.",
      errorDetails: %{reason: to_string(reason)}
    })
  end

  def call(conn, {:error, :unauthorized}) do
    call(conn, {:error, 401, "UNAUTHORIZED", "Sign in to continue.", nil})
  end

  def call(conn, {:error, :not_found, code, message}) do
    call(conn, {:error, 404, code, message, nil})
  end
end
