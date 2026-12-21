defmodule PersonalFinancialWeb.ErrorJSON do
  @moduledoc """
  Renders every non-2xx Phoenix error into the standard Wanaka JSON envelope:

      {"errorCode": "...", "errorMessage": "...", "errorDetails": null}
  """

  def render("400.json", %{reason: %Plug.Parsers.ParseError{} = err}) do
    %{
      errorCode: "INVALID_REQUEST_BODY",
      errorMessage: "The request body could not be parsed.",
      errorDetails: %{reason: Exception.message(err)}
    }
  end

  def render("400.json", _assigns) do
    %{
      errorCode: "INVALID_REQUEST_BODY",
      errorMessage: "The request body could not be parsed.",
      errorDetails: nil
    }
  end

  def render("404.json", _assigns) do
    %{
      errorCode: "ROUTE_NOT_FOUND",
      errorMessage: "The requested endpoint does not exist.",
      errorDetails: nil
    }
  end

  def render("405.json", _assigns) do
    %{
      errorCode: "METHOD_NOT_ALLOWED",
      errorMessage: "Method not allowed.",
      errorDetails: nil
    }
  end

  def render("415.json", _assigns) do
    %{
      errorCode: "UNSUPPORTED_MEDIA_TYPE",
      errorMessage: "Unsupported media type.",
      errorDetails: nil
    }
  end

  def render("500.json", _assigns) do
    %{
      errorCode: "INTERNAL_ERROR",
      errorMessage: "An unexpected error occurred.",
      errorDetails: nil
    }
  end

  def render(template, _assigns) do
    status_str = String.trim_trailing(template, ".json")

    %{
      errorCode: default_code(status_str),
      errorMessage: Phoenix.Controller.status_message_from_template(template),
      errorDetails: nil
    }
  end

  defp default_code("401"), do: "UNAUTHORIZED"
  defp default_code("403"), do: "FORBIDDEN"
  defp default_code("406"), do: "NOT_ACCEPTABLE"
  defp default_code("409"), do: "CONFLICT"
  defp default_code("422"), do: "UNPROCESSABLE_ENTITY"
  defp default_code("429"), do: "RATE_LIMITED"
  defp default_code("503"), do: "SERVICE_UNAVAILABLE"
  defp default_code(code), do: "HTTP_#{code}"
end
