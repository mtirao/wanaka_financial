defmodule EquityDashboardWeb.Router do
  use EquityDashboardWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {EquityDashboardWeb.Layouts, :root}
    plug :protect_from_forgery
    plug EquityDashboardWeb.Plugs.BrowserSession
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/api", EquityDashboardWeb do
    pipe_through :api

    get "/health", HealthController, :index
  end

  scope "/session", EquityDashboardWeb do
    pipe_through :browser

    post "/login", BrowserAuthController, :login
    post "/logout", BrowserAuthController, :logout
  end

  scope "/", EquityDashboardWeb do
    pipe_through :browser

    live_session :guest,
      on_mount: [{EquityDashboardWeb.LiveAuth, :redirect_if_authenticated}] do
      live "/login", AuthLive, :login
    end

    live_session :authenticated,
      on_mount: [{EquityDashboardWeb.LiveAuth, :ensure_authenticated}] do
      live "/", DashboardLive, :index
      live "/equities/:ticker", EquityWorkbenchLive, :show
      live "/watchlist", WatchlistLive, :index
      live "/trades", TradesLive, :index
      live "/investor-profile", InvestorProfileLive, :index
      live "/settings", SettingsLive, :index
    end
  end
end
