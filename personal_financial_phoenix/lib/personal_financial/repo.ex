defmodule PersonalFinancial.Repo do
  use Ecto.Repo,
    otp_app: :personal_financial,
    adapter: Ecto.Adapters.Postgres
end
