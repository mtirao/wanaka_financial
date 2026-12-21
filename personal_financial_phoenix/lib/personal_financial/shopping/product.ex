defmodule PersonalFinancial.Shopping.Product do
  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: false}
  @foreign_key_type :string

  schema "products" do
    field :user_id, :string
    field :name, :string
    field :brand, :string
    field :presentation, :string
    field :default_unit, :string, default: "unit"
    field :created_at, :utc_datetime_usec
    field :updated_at, :utc_datetime_usec
  end
end
