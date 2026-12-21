defmodule PersonalFinancial.Expenses.Expense do
  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: false}
  @foreign_key_type :string

  schema "expenses" do
    field :user_id, :string
    field :date, :date
    field :spent_time, :string
    field :amount, :decimal
    field :currency, :string
    field :category, :string
    field :description, :string
    field :created_at, :utc_datetime_usec
    field :updated_at, :utc_datetime_usec
  end
end
