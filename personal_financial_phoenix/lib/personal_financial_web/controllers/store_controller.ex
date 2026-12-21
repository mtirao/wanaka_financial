defmodule PersonalFinancialWeb.StoreController do
  use PersonalFinancialWeb, :controller

  alias PersonalFinancial.{Shopping, Validation}

  def index(conn, _params) do
    json(conn, Shopping.list_stores(conn.assigns.current_user.user_id))
  end

  def create(conn, params) do
    with {:ok, dto} <- Shopping.create_store(conn.assigns.current_user.user_id, params) do
      conn |> put_status(201) |> json(dto)
    end
  end

  def show(conn, %{"id" => raw_id}) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         {:ok, dto} <- Shopping.get_store(conn.assigns.current_user.user_id, id) do
      json(conn, dto)
    end
  end

  def update(conn, %{"id" => raw_id} = params) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         {:ok, dto} <- Shopping.update_store(conn.assigns.current_user.user_id, id, params) do
      json(conn, dto)
    end
  end

  def patch(conn, %{"id" => raw_id} = params) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         {:ok, dto} <- Shopping.patch_store(conn.assigns.current_user.user_id, id, params) do
      json(conn, dto)
    end
  end

  def delete(conn, %{"id" => raw_id}) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         :ok <- Shopping.delete_store(conn.assigns.current_user.user_id, id) do
      send_resp(conn, 204, "")
    end
  end
end
