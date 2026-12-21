defmodule PersonalFinancial.Holdings.Valuation do
  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: false}

  schema "valuations" do
    field :asset_id, :binary_id
    field :value, :decimal
    field :valued_at, :date
    field :note, :string
    field :created_at, :utc_datetime_usec
  end
end
