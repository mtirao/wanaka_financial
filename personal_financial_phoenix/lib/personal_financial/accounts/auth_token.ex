defmodule PersonalFinancial.Accounts.AuthToken do
  use Ecto.Schema

  @primary_key {:token_hash, :string, autogenerate: false}
  @foreign_key_type :string

  schema "auth_tokens" do
    field :user_id, :string
    field :purpose, :string
    field :expires_at, :utc_datetime_usec
    field :used_at, :utc_datetime_usec
    field :created_at, :utc_datetime_usec
  end
end
