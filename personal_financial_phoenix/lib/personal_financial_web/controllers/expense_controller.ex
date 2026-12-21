defmodule PersonalFinancialWeb.ExpenseController do
  use PersonalFinancialWeb, :controller

  alias PersonalFinancial.{Expenses, Validation}

  def index(conn, params) do
    with {:ok, from_day} <- parse_optional_date(Map.get(params, "from"), "from"),
         {:ok, to_day} <- parse_optional_date(Map.get(params, "to"), "to") do
      json(conn, Expenses.list_expenses(conn.assigns.current_user.user_id, from_day, to_day))
    end
  end

  def create(conn, params) do
    with {:ok, dto} <- Expenses.create_expense(conn.assigns.current_user.user_id, params) do
      conn |> put_status(201) |> json(dto)
    end
  end

  def show(conn, %{"id" => raw_id}) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         {:ok, dto} <- Expenses.get_expense(conn.assigns.current_user.user_id, id) do
      json(conn, dto)
    end
  end

  def update(conn, %{"id" => raw_id} = params) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         {:ok, dto} <- Expenses.update_expense(conn.assigns.current_user.user_id, id, params) do
      json(conn, dto)
    end
  end

  def patch(conn, %{"id" => raw_id} = params) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         {:ok, dto} <- Expenses.patch_expense(conn.assigns.current_user.user_id, id, params) do
      json(conn, dto)
    end
  end

  def delete(conn, %{"id" => raw_id}) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         :ok <- Expenses.delete_expense(conn.assigns.current_user.user_id, id) do
      send_resp(conn, 204, "")
    end
  end

  defp parse_optional_date(nil, _field), do: {:ok, nil}
  defp parse_optional_date("", _field), do: {:ok, nil}

  defp parse_optional_date(raw, field) do
    case Validation.parse_iso_date(raw) do
      {:ok, d} -> {:ok, d}
      :error -> {:error, 400, "INVALID_PATH_PARAMETER", "A path or query parameter is invalid.", %{reason: "#{field} must be YYYY-MM-DD"}}
    end
  end
end
