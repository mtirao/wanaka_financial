defmodule PersonalFinancialWeb.ProductController do
  use PersonalFinancialWeb, :controller

  alias PersonalFinancial.{Shopping, Validation}

  def index(conn, params) do
    json(conn, Shopping.list_products(conn.assigns.current_user.user_id, Map.get(params, "q")))
  end

  def create(conn, params) do
    with {:ok, dto} <- Shopping.create_product(conn.assigns.current_user.user_id, params) do
      conn |> put_status(201) |> json(dto)
    end
  end

  def show(conn, %{"id" => raw_id}) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         {:ok, dto} <- Shopping.get_product(conn.assigns.current_user.user_id, id) do
      json(conn, dto)
    end
  end

  def update(conn, %{"id" => raw_id} = params) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         {:ok, dto} <- Shopping.update_product(conn.assigns.current_user.user_id, id, params) do
      json(conn, dto)
    end
  end

  def patch(conn, %{"id" => raw_id} = params) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         {:ok, dto} <- Shopping.patch_product(conn.assigns.current_user.user_id, id, params) do
      json(conn, dto)
    end
  end

  def delete(conn, %{"id" => raw_id}) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         :ok <- Shopping.delete_product(conn.assigns.current_user.user_id, id) do
      send_resp(conn, 204, "")
    end
  end

  def prices(conn, %{"id" => raw_id} = params) do
    currency =
      case Map.get(params, "currency") do
        c when is_binary(c) and c != "" -> c
        _ -> "USD"
      end

    with {:ok, id} <- Validation.parse_uuid(raw_id),
         {:ok, dto} <- Shopping.product_prices(conn.assigns.current_user.user_id, id, currency) do
      json(conn, dto)
    end
  end
end
