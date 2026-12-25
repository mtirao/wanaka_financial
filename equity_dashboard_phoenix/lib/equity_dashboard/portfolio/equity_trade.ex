defmodule EquityDashboard.Portfolio.EquityTrade do
  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: false}

  schema "equity_trades" do
    field :user_id, :string
    field :asset_id, :binary_id
    field :ticker, :string
    field :side, :string
    field :quantity, :decimal
    field :price, :decimal
    field :fees, :decimal, default: Decimal.new(0)
    field :currency, :string
    field :executed_at, :date
    field :thesis_note, :string
    field :report_id, :binary_id
    field :created_at, :utc_datetime_usec
  end
end
