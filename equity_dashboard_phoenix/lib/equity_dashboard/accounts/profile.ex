defmodule EquityDashboard.Accounts.Profile do
  use Ecto.Schema

  @primary_key {:user_id, :string, autogenerate: false}

  schema "profiles" do
    field :first_name, :string
    field :last_name, :string
    field :email, :string
    field :cell_phone, :string
    field :phone, :string
    field :gender, :string
    field :address, :string
    field :city, :string
  end
end
