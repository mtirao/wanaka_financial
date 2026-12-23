defmodule PersonalFinancialWeb.ShoppingListController do
  use PersonalFinancialWeb, :controller

  alias PersonalFinancial.{Shopping, Validation}

  def index(conn, params) do
    with {:ok, status} <- parse_status(Map.get(params, "status")),
         {:ok, store_id} <- parse_opt_uuid(Map.get(params, "storeId")),
         {:ok, from_day} <- parse_opt_date(Map.get(params, "from"), "from"),
         {:ok, to_day} <- parse_opt_date(Map.get(params, "to"), "to") do
      json(
        conn,
        Shopping.list_shopping_lists(conn.assigns.current_user.user_id, %{
          status: status,
          store_id: store_id,
          from: from_day,
          to: to_day
        })
      )
    end
  end

  def create(conn, params) do
    with {:ok, dto} <- Shopping.create_shopping_list(conn.assigns.current_user.user_id, params) do
      conn |> put_status(201) |> json(dto)
    end
  end

  def show(conn, %{"id" => raw_id}) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         {:ok, dto} <- Shopping.get_shopping_list(conn.assigns.current_user.user_id, id) do
      json(conn, dto)
    end
  end

  def update(conn, %{"id" => raw_id} = params) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         {:ok, dto} <- Shopping.update_shopping_list(conn.assigns.current_user.user_id, id, params) do
      json(conn, dto)
    end
  end

  def patch(conn, %{"id" => raw_id} = params) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         {:ok, dto} <- Shopping.patch_shopping_list(conn.assigns.current_user.user_id, id, params) do
      json(conn, dto)
    end
  end

  def delete(conn, %{"id" => raw_id} = params) do
    delete_exp? = Map.get(params, "deleteExpense") in ["true", "1", true]

    with {:ok, id} <- Validation.parse_uuid(raw_id),
         :ok <- Shopping.delete_shopping_list(conn.assigns.current_user.user_id, id, delete_exp?) do
      send_resp(conn, 204, "")
    end
  end

  def complete(conn, %{"id" => raw_id}) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         {:ok, dto} <- Shopping.complete_shopping_list(conn.assigns.current_user.user_id, id) do
      json(conn, dto)
    end
  end

  def reopen(conn, %{"id" => raw_id}) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         {:ok, dto} <- Shopping.reopen_shopping_list(conn.assigns.current_user.user_id, id) do
      json(conn, dto)
    end
  end

  def duplicate(conn, %{"id" => raw_id} = params) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         {:ok, dto} <- Shopping.duplicate_shopping_list(conn.assigns.current_user.user_id, id, Map.delete(params, "id")) do
      conn |> put_status(201) |> json(dto)
    end
  end

  def share(conn, %{"id" => raw_id}) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         {:ok, share_info} <- Shopping.share_shopping_list(conn.assigns.current_user.user_id, id) do
      share_url = PersonalFinancialWeb.Endpoint.url() <> "/shared/shopping/" <> share_info.shareToken
      json(conn, Map.put(share_info, :shareUrl, share_url))
    end
  end

  def unshare(conn, %{"id" => raw_id}) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         :ok <- Shopping.revoke_shopping_list_share(conn.assigns.current_user.user_id, id) do
      send_resp(conn, 204, "")
    end
  end

  defp parse_status(nil), do: {:ok, nil}
  defp parse_status(""), do: {:ok, nil}
  defp parse_status(s) when s in ["open", "completed"], do: {:ok, s}
  defp parse_status(_), do: {:error, 400, "INVALID_PATH_PARAMETER", "A path or query parameter is invalid.", %{reason: "status must be open or completed"}}

  defp parse_opt_uuid(nil), do: {:ok, nil}
  defp parse_opt_uuid(""), do: {:ok, nil}
  defp parse_opt_uuid(raw), do: Validation.parse_uuid(raw)

  defp parse_opt_date(nil, _), do: {:ok, nil}
  defp parse_opt_date("", _), do: {:ok, nil}

  defp parse_opt_date(raw, field) do
    case Validation.parse_iso_date(raw) do
      {:ok, d} -> {:ok, d}
      :error -> {:error, 400, "INVALID_PATH_PARAMETER", "A path or query parameter is invalid.", %{reason: "#{field} must be YYYY-MM-DD"}}
    end
  end
end
