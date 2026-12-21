defmodule PersonalFinancial.Application do
  @moduledoc false
  use Application

  @impl true
  def start(_type, _args) do
    children = [
      PersonalFinancialWeb.Telemetry,
      PersonalFinancial.Repo,
      {Phoenix.PubSub, name: PersonalFinancial.PubSub},
      PersonalFinancial.RateLimiter,
      PersonalFinancial.Fx.Cache,
      PersonalFinancial.Equities.Service,
      {Oban, Application.fetch_env!(:personal_financial, Oban)},
      PersonalFinancialWeb.Endpoint
    ]

    opts = [strategy: :one_for_one, name: PersonalFinancial.Supervisor]
    Supervisor.start_link(children, opts)
  end

  @impl true
  def config_change(changed, _new, removed) do
    PersonalFinancialWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
