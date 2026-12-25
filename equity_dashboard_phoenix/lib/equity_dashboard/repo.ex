defmodule EquityDashboard.Repo do
  use Ecto.Repo,
    otp_app: :equity_dashboard,
    adapter: Ecto.Adapters.Postgres
end
