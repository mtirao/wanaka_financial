defmodule PersonalFinancialWeb.AssetController do
  use PersonalFinancialWeb, :controller

  alias PersonalFinancial.{Holdings, Validation}

  def index(conn, params) do
    with {:ok, kind} <- parse_kind_param(Map.get(params, "kind")) do
      json(conn, Holdings.list_assets(conn.assigns.current_user.user_id, kind))
    end
  end

  def create(conn, params) do
    with {:ok, dto} <- Holdings.create_asset(conn.assigns.current_user.user_id, params) do
      conn |> put_status(201) |> json(dto)
    end
  end

  def show(conn, %{"id" => raw_id}) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         {:ok, dto} <- Holdings.get_asset(conn.assigns.current_user.user_id, id) do
      json(conn, dto)
    end
  end

  def update(conn, %{"id" => raw_id} = params) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         {:ok, dto} <- Holdings.update_asset(conn.assigns.current_user.user_id, id, params) do
      json(conn, dto)
    end
  end

  def patch(conn, %{"id" => raw_id} = params) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         {:ok, dto} <- Holdings.patch_asset(conn.assigns.current_user.user_id, id, params) do
      json(conn, dto)
    end
  end

  def delete(conn, %{"id" => raw_id}) do
    with {:ok, id} <- Validation.parse_uuid(raw_id),
         :ok <- Holdings.delete_asset(conn.assigns.current_user.user_id, id) do
      send_resp(conn, 204, "")
    end
  end

  defp parse_kind_param(nil), do: {:ok, nil}
  defp parse_kind_param(""), do: {:ok, nil}
  defp parse_kind_param(k) when k in ["asset", "liability"], do: {:ok, k}

  defp parse_kind_param(_),
    do: {:error, 400, "INVALID_PATH_PARAMETER", "A path or query parameter is invalid.", %{reason: "kind must be asset or liability"}}
end
