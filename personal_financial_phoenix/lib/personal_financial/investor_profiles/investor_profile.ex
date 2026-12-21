defmodule PersonalFinancial.InvestorProfiles.InvestorProfile do
  use Ecto.Schema

  @primary_key {:user_id, :string, autogenerate: false}
  @foreign_key_type :string

  schema "investor_profiles" do
    field :time_horizon_years, :integer
    field :emergency_fund_months, :integer
    field :investable_amount, :decimal
    field :monthly_contribution, :decimal
    field :currency, :string

    field :experience_level, :string
    field :max_acceptable_loss_pct, :integer
    field :market_drop_reaction, :string
    field :esg_preference, :boolean

    field :capacity_score, :integer
    field :tolerance_score, :integer
    field :risk_score, :integer
    field :risk_tier, :string
    field :equities_pct, :integer
    field :fixed_income_pct, :integer
    field :alternatives_pct, :integer
    field :cash_pct, :integer

    field :created_at, :utc_datetime_usec
    field :updated_at, :utc_datetime_usec
  end
end
