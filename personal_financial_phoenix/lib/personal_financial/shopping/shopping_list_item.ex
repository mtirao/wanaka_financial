defmodule PersonalFinancial.Shopping.ShoppingListItem do
  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: false}

  schema "shopping_list_items" do
    field :shopping_list_id, :binary_id
    field :product_id, :binary_id
    field :unit, :string
    field :quantity, :decimal
    field :unit_price, :decimal
    field :total_price, :decimal
    field :purchased, :boolean, default: false
    field :notes, :string
    field :position, :integer, default: 0
    field :created_at, :utc_datetime_usec
    field :updated_at, :utc_datetime_usec
  end
end
