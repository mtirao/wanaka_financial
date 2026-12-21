defmodule PersonalFinancial.Nudges.NudgeGoal do
  use Ecto.Schema

  @primary_key {:user_id, :string, autogenerate: false}
  @foreign_key_type :string

  schema "nudge_goals" do
    field :goal_name, :string
    field :target_amount, :decimal
    field :current_amount, :decimal, default: Decimal.new(0)
    field :rescued_cash_total, :decimal, default: Decimal.new(0)
    field :currency, :string
    field :target_categories, :string, default: "dining,shopping,entertainment"
    field :notifications_enabled, :boolean, default: true
    field :created_at, :utc_datetime_usec
    field :updated_at, :utc_datetime_usec
  end
end
