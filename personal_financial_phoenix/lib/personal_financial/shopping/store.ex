defmodule PersonalFinancial.Shopping.Store do
  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: false}
  @foreign_key_type :string

  schema "stores" do
    field :user_id, :string
    field :name, :string
    field :address, :string
    field :latitude, :float
    field :longitude, :float
    field :created_at, :utc_datetime_usec
    field :updated_at, :utc_datetime_usec
  end
end
