defmodule PersonalFinancial.Nudges.NudgeLog do
  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: false}
  @foreign_key_type :string

  schema "nudges_log" do
    field :user_id, :string
    field :critical_day, :string
    field :critical_category, :string
    field :critical_hour, :integer
    field :trigger_day, :string
    field :trigger_hour, :integer
    field :trigger_minute, :integer
    field :vulnerability_score, :decimal
    field :nudge_message, :string
    field :estimated_saved, :decimal
    field :currency, :string
    field :outcome, :string, default: "pending"
    field :actual_saved, :decimal
    field :created_at, :utc_datetime_usec
    field :resolved_at, :utc_datetime_usec
  end
end
