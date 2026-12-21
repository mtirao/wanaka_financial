defmodule PersonalFinancial.Accounts.InviteCode do
  use Ecto.Schema

  @primary_key {:code, :string, autogenerate: false}
  @foreign_key_type :string

  schema "invite_codes" do
    field :max_uses, :integer, default: 1
    field :uses_count, :integer, default: 0
    field :expires_at, :utc_datetime_usec
    field :revoked_at, :utc_datetime_usec
    field :note, :string
    field :created_by, :string
    field :created_at, :utc_datetime_usec
  end
end
