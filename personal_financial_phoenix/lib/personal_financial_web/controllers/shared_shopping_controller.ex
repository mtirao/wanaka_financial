defmodule PersonalFinancialWeb.SharedShoppingController do
  @moduledoc """
  Public, unauthenticated API endpoints for shared shopping lists.

  Recipients holding a valid capability token can view the list and ONLY
  mark items as purchased and update item prices while the list is open.
  """
  use PersonalFinancialWeb, :controller

  alias PersonalFinancial.{Shopping, Validation}

  def show(conn, %{"token" => token}) do
    with {:ok, dto} <- Shopping.get_shared_shopping_list(token) do
      json(conn, dto)
    end
  end

  def patch_item(conn, %{"token" => token, "item_id" => raw_item_id} = params) do
    body = params |> Map.delete("token") |> Map.delete("item_id")

    with {:ok, item_id} <- Validation.parse_uuid(raw_item_id),
         {:ok, dto} <- Shopping.patch_shared_shopping_item(token, item_id, body) do
      json(conn, dto)
    end
  end
end
