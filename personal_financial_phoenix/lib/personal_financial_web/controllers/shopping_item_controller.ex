defmodule PersonalFinancialWeb.ShoppingItemController do
  use PersonalFinancialWeb, :controller

  alias PersonalFinancial.{Shopping, Validation}

  def create(conn, %{"shopping_list_id" => raw_lid} = params) do
    with {:ok, lid} <- Validation.parse_uuid(raw_lid),
         {:ok, dto} <- Shopping.create_item(conn.assigns.current_user.user_id, lid, params) do
      conn |> put_status(201) |> json(dto)
    end
  end

  def update(conn, %{"shopping_list_id" => raw_lid, "item_id" => raw_iid} = params) do
    with {:ok, lid} <- Validation.parse_uuid(raw_lid),
         {:ok, iid} <- Validation.parse_uuid(raw_iid),
         {:ok, dto} <- Shopping.update_item(conn.assigns.current_user.user_id, lid, iid, params) do
      json(conn, dto)
    end
  end

  def patch(conn, %{"shopping_list_id" => raw_lid, "item_id" => raw_iid} = params) do
    with {:ok, lid} <- Validation.parse_uuid(raw_lid),
         {:ok, iid} <- Validation.parse_uuid(raw_iid),
         {:ok, dto} <- Shopping.patch_item(conn.assigns.current_user.user_id, lid, iid, params) do
      json(conn, dto)
    end
  end

  def delete(conn, %{"shopping_list_id" => raw_lid, "item_id" => raw_iid}) do
    with {:ok, lid} <- Validation.parse_uuid(raw_lid),
         {:ok, iid} <- Validation.parse_uuid(raw_iid),
         :ok <- Shopping.delete_item(conn.assigns.current_user.user_id, lid, iid) do
      send_resp(conn, 204, "")
    end
  end
end
