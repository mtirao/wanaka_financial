defmodule EquityDashboard.Watchlist do
  @moduledoc """
  CRUD for `equity_watchlist_items` so users can track and research candidate
  stocks before buying them into their Wanaka portfolio.
  """
  import Ecto.Query

  alias EquityDashboard.{Events, Repo, Validation}
  alias EquityDashboard.Watchlist.WatchlistItem

  def list_items(user_id) when is_binary(user_id) do
    Repo.all(
      from w in WatchlistItem,
        where: w.user_id == ^user_id,
        order_by: [asc: fragment("upper(?)", w.ticker)]
    )
  end

  def get_by_ticker(user_id, ticker) when is_binary(user_id) and is_binary(ticker) do
    up = ticker |> String.trim() |> String.upcase()

    Repo.one(
      from w in WatchlistItem,
        where: w.user_id == ^user_id and fragment("upper(?)", w.ticker) == ^up,
        limit: 1
    )
  end

  def upsert_item(user_id, params) when is_binary(user_id) and is_map(params) do
    with {:ok, ticker} <- Validation.normalize_ticker(params["ticker"] || params[:ticker]),
         {:ok, currency} <- parse_currency(params["currency"] || params[:currency] || "USD"),
         {:ok, target_buy} <- parse_opt_price(params["target_buy_price"] || params[:target_buy_price], "Target buy price"),
         {:ok, target_sell} <- parse_opt_price(params["target_sell_price"] || params[:target_sell_price], "Target sell price") do
      now = DateTime.utc_now()
      company_name = Validation.normalize_optional(params["company_name"] || params[:company_name])
      exchange = Validation.normalize_optional(params["exchange"] || params[:exchange])
      notes = Validation.normalize_optional(params["notes"] || params[:notes])

      res =
        case get_by_ticker(user_id, ticker) do
          nil ->
            %WatchlistItem{
              id: Ecto.UUID.generate(),
              user_id: user_id,
              ticker: ticker,
              company_name: company_name,
              exchange: exchange,
              currency: currency,
              target_buy_price: target_buy,
              target_sell_price: target_sell,
              notes: notes,
              created_at: now,
              updated_at: now
            }
            |> Repo.insert!()

          %WatchlistItem{} = existing ->
            {_, [updated | _]} =
              from(w in WatchlistItem, where: w.id == ^existing.id and w.user_id == ^user_id, select: w)
              |> Repo.update_all(
                set: [
                  company_name: company_name || existing.company_name,
                  exchange: exchange || existing.exchange,
                  currency: currency,
                  target_buy_price: target_buy,
                  target_sell_price: target_sell,
                  notes: notes,
                  updated_at: now
                ]
              )

            updated
        end

      Events.broadcast(user_id, :watchlist_changed)
      {:ok, res}
    end
  end

  def delete_item(user_id, id) when is_binary(user_id) and is_binary(id) do
    case Validation.parse_uuid(id) do
      {:ok, uuid} ->
        case Repo.delete_all(from w in WatchlistItem, where: w.user_id == ^user_id and w.id == ^uuid) do
          {0, _} -> {:error, :not_found}
          {_, _} ->
            Events.broadcast(user_id, :watchlist_changed)
            :ok
        end

      :error ->
        {:error, :not_found}
    end
  end

  defp parse_currency(val) when is_binary(val) do
    up = String.upcase(String.trim(val))
    if Validation.valid_currency?(up), do: {:ok, up}, else: {:error, "Currency must be a 3-letter ISO code."}
  end

  defp parse_currency(_), do: {:error, "Currency is required."}

  defp parse_opt_price(nil, _label), do: {:ok, nil}
  defp parse_opt_price("", _label), do: {:ok, nil}

  defp parse_opt_price(raw, label) do
    case Validation.parse_decimal(raw) do
      {:ok, d} ->
        if Decimal.compare(d, 0) != :lt, do: {:ok, Decimal.round(d, 4)}, else: {:error, "#{label} must be 0 or greater."}

      :error ->
        {:error, "#{label} must be a valid number."}
    end
  end
end
