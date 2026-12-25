defmodule EquityDashboard.Application do
  @moduledoc false
  use Application

  @impl true
  def start(_type, _args) do
    children = [
      EquityDashboard.Repo,
      {Phoenix.PubSub, name: EquityDashboard.PubSub},
      {Task.Supervisor, name: EquityDashboard.TaskSupervisor},
      EquityDashboard.MarketData.Cache,
      EquityDashboard.MarketData.YahooSession,
      EquityDashboardWeb.Endpoint
    ]

    opts = [strategy: :one_for_one, name: EquityDashboard.Supervisor]
    Supervisor.start_link(children, opts)
  end

  @impl true
  def config_change(changed, _new, removed) do
    EquityDashboardWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
