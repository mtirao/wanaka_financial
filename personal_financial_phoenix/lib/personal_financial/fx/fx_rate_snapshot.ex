defmodule PersonalFinancial.Fx.FxRateSnapshot do
  use Ecto.Schema

  @primary_key {:as_of, :date, autogenerate: false}

  schema "fx_rate_snapshots" do
    field :source, :string
    field :rates, :map
    field :fetched_at, :utc_datetime_usec
  end
end
