defmodule EquityDashboard.Watchlist.WatchlistItem do
  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: false}

  schema "equity_watchlist_items" do
    field :user_id, :string
    field :ticker, :string
    field :company_name, :string
    field :exchange, :string
    field :currency, :string, default: "USD"
    field :target_buy_price, :decimal
    field :target_sell_price, :decimal
    field :notes, :string
    field :created_at, :utc_datetime_usec
    field :updated_at, :utc_datetime_usec
  end
end
