defmodule EquityDashboard.Portfolio.Asset do
  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: false}

  schema "assets" do
    field :user_id, :string
    field :kind, :string
    field :name, :string
    field :category, :string
    field :currency, :string
    field :notes, :string
    field :quantity, :decimal
    field :created_at, :utc_datetime_usec
    field :updated_at, :utc_datetime_usec
  end
end
