defmodule EquityDashboard.Accounts.User do
  use Ecto.Schema

  @primary_key {:id, :string, autogenerate: false}

  schema "users" do
    field :username, :string
    field :password_hash, :string
    field :status, :string, default: "enabled"
    field :email_verified_at, :utc_datetime_usec
    field :created_at, :utc_datetime_usec
  end
end
