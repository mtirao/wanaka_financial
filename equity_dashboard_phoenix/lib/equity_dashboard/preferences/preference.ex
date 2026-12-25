defmodule EquityDashboard.Preferences.Preference do
  use Ecto.Schema

  @primary_key {:user_id, :string, autogenerate: false}

  schema "preferences" do
    field :base_currency, :string
    field :equity_ai_provider, :string
    field :equity_ai_model, :string
    field :updated_at, :utc_datetime_usec
  end
end
