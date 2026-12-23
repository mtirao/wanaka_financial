defmodule PersonalFinancial.Shopping.ShoppingList do
  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: false}
  @foreign_key_type :string

  schema "shopping_lists" do
    field :user_id, :string
    field :store_id, :binary_id
    field :title, :string
    field :shopping_date, :date
    field :currency, :string
    field :category, :string, default: "groceries"
    field :status, :string, default: "open"
    field :expense_id, :binary_id
    field :notes, :string
    field :share_token, :string
    field :shared_at, :utc_datetime_usec
    field :created_at, :utc_datetime_usec
    field :updated_at, :utc_datetime_usec
    field :completed_at, :utc_datetime_usec
  end
end
