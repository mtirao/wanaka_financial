defmodule PersonalFinancialWeb.ValuationController do
  use PersonalFinancialWeb, :controller

  alias PersonalFinancial.{Holdings, Validation}

  def all(conn, _params) do
    json(conn, Holdings.list_all_valuations(conn.assigns.current_user.user_id))
  end

  def index(conn, %{"asset_id" => raw_aid}) do
    with {:ok, aid} <- Validation.parse_uuid(raw_aid),
         {:ok, list} <- Holdings.list_valuations(conn.assigns.current_user.user_id, aid) do
      json(conn, list)
    end
  end

  def create(conn, %{"asset_id" => raw_aid} = params) do
    with {:ok, aid} <- Validation.parse_uuid(raw_aid),
         {:ok, dto} <- Holdings.create_valuation(conn.assigns.current_user.user_id, aid, params) do
      conn |> put_status(201) |> json(dto)
    end
  end

  def show(conn, %{"asset_id" => raw_aid, "valuation_id" => raw_vid}) do
    with {:ok, aid} <- Validation.parse_uuid(raw_aid),
         {:ok, vid} <- Validation.parse_uuid(raw_vid),
         {:ok, dto} <- Holdings.get_valuation(conn.assigns.current_user.user_id, aid, vid) do
      json(conn, dto)
    end
  end

  def update(conn, %{"asset_id" => raw_aid, "valuation_id" => raw_vid} = params) do
    with {:ok, aid} <- Validation.parse_uuid(raw_aid),
         {:ok, vid} <- Validation.parse_uuid(raw_vid),
         {:ok, dto} <- Holdings.update_valuation(conn.assigns.current_user.user_id, aid, vid, params) do
      json(conn, dto)
    end
  end

  def patch(conn, %{"asset_id" => raw_aid, "valuation_id" => raw_vid} = params) do
    with {:ok, aid} <- Validation.parse_uuid(raw_aid),
         {:ok, vid} <- Validation.parse_uuid(raw_vid),
         {:ok, dto} <- Holdings.patch_valuation(conn.assigns.current_user.user_id, aid, vid, params) do
      json(conn, dto)
    end
  end

  def delete(conn, %{"asset_id" => raw_aid, "valuation_id" => raw_vid}) do
    with {:ok, aid} <- Validation.parse_uuid(raw_aid),
         {:ok, vid} <- Validation.parse_uuid(raw_vid),
         :ok <- Holdings.delete_valuation(conn.assigns.current_user.user_id, aid, vid) do
      send_resp(conn, 204, "")
    end
  end
end
