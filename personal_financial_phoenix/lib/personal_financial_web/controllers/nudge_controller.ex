defmodule PersonalFinancialWeb.NudgeController do
  use PersonalFinancialWeb, :controller

  alias PersonalFinancial.{Nudges, Validation}

  def dashboard(conn, _params) do
    json(conn, Nudges.get_dashboard(conn.assigns.current_user.user_id))
  end

  def upsert_goal(conn, params) do
    with {:ok, dto} <- Nudges.upsert_goal(conn.assigns.current_user.user_id, params) do
      json(conn, dto)
    end
  end

  def analyze(conn, params) do
    with {:ok, tz_offset} <- parse_opt_int(Map.get(params, "tzOffsetMinutes"), 0, "tzOffsetMinutes"),
         {:ok, lookback} <- parse_opt_int(Map.get(params, "lookbackDays"), 90, "lookbackDays"),
         {:ok, dto} <- Nudges.analyze(conn.assigns.current_user.user_id, tz_offset, lookback) do
      json(conn, dto)
    end
  end

  def history(conn, params) do
    with {:ok, limit} <- parse_opt_int(Map.get(params, "limit"), 20, "limit") do
      json(conn, Nudges.list_history(conn.assigns.current_user.user_id, limit))
    end
  end

  def resolve(conn, %{"id" => raw_id} = params) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         {:ok, dto} <- Nudges.resolve(conn.assigns.current_user.user_id, id, params) do
      json(conn, dto)
    end
  end

  defp parse_opt_int(nil, default, _field), do: {:ok, default}
  defp parse_opt_int("", default, _field), do: {:ok, default}

  defp parse_opt_int(raw, _default, field) when is_binary(raw) do
    case Integer.parse(String.trim(raw)) do
      {n, ""} -> {:ok, n}
      _ -> {:error, 400, "INVALID_PATH_PARAMETER", "A path or query parameter is invalid.", %{reason: "#{field} must be an integer"}}
    end
  end

  defp parse_opt_int(n, _default, _field) when is_integer(n), do: {:ok, n}
  defp parse_opt_int(_, _default, field), do: {:error, 400, "INVALID_PATH_PARAMETER", "A path or query parameter is invalid.", %{reason: "#{field} must be an integer"}}
end
