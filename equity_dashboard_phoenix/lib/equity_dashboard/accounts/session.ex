defmodule EquityDashboard.Accounts.Session do
  use Ecto.Schema

  @primary_key {:token_hash, :string, autogenerate: false}

  schema "sessions" do
    field :user_id, :string
    field :created_at, :utc_datetime_usec
    field :expires_at, :utc_datetime_usec
  end
end
