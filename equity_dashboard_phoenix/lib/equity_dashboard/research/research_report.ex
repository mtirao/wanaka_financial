defmodule EquityDashboard.Research.ResearchReport do
  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: false}

  schema "equity_research_reports" do
    field :user_id, :string
    field :ticker, :string
    field :company_name, :string
    field :provider, :string
    field :model, :string
    field :action, :string
    field :conviction, :string
    field :current_price, :decimal
    field :fair_value_low, :decimal
    field :fair_value_high, :decimal
    field :currency, :string
    field :summary, :string
    field :report_json, :map
    field :created_at, :utc_datetime_usec
  end
end
