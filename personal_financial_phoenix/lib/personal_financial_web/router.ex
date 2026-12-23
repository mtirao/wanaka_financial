defmodule PersonalFinancialWeb.Router do
  use PersonalFinancialWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {PersonalFinancialWeb.Layouts, :root}
    plug :protect_from_forgery
    plug PersonalFinancialWeb.Plugs.BrowserSession
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  pipeline :authenticated do
    plug PersonalFinancialWeb.Plugs.SessionAuth
  end

  pipeline :investor_gated do
    plug PersonalFinancialWeb.Plugs.InvestorProfileGate
  end

  # Universal Links (iOS/macOS) & App Links (Android)
  scope "/.well-known", PersonalFinancialWeb do
    pipe_through :api

    get "/apple-app-site-association", WellKnownController, :apple_app_site_association
    get "/assetlinks.json", WellKnownController, :assetlinks
  end

  # Browser auth form posts (sets/clears the shared HttpOnly wanaka_session cookie)
  scope "/session", PersonalFinancialWeb do
    pipe_through :browser

    post "/login", BrowserAuthController, :login
    post "/register", BrowserAuthController, :register
    post "/logout", BrowserAuthController, :logout
  end

  # Phase 4 Phoenix LiveView Web UI
  scope "/", PersonalFinancialWeb do
    pipe_through :browser

    live_session :public,
      on_mount: [{PersonalFinancialWeb.LiveAuth, :mount_current_user}] do
      live "/", HomeLive, :index
      live "/privacy", LegalLive, :privacy
      live "/terms", LegalLive, :terms
      live "/shared/shopping/:token", SharedShoppingLive, :show
    end

    live_session :guest,
      on_mount: [{PersonalFinancialWeb.LiveAuth, :redirect_if_authenticated}] do
      live "/login", AuthLive, :login
      live "/register", AuthLive, :register
      live "/forgot-password", AuthLive, :forgot_password
      live "/reset-password", AuthLive, :reset_password
      live "/verify-email", AuthLive, :verify_email
    end

    live_session :authenticated,
      on_mount: [{PersonalFinancialWeb.LiveAuth, :ensure_authenticated}] do
      live "/overview", OverviewLive, :index
      live "/assets", HoldingsLive, :assets
      live "/assets/:id", AssetDetailLive, :assets
      live "/debts", HoldingsLive, :debts
      live "/debts/:id", AssetDetailLive, :debts
      live "/expenses", ExpensesLive, :index
      live "/shopping", ShoppingLive, :index
      live "/shopping/:id", ShoppingDetailLive, :show
      live "/nudges", NudgesLive, :index
      live "/investor-profile", InvestorProfileLive, :index
      live "/profile", ProfileLive, :index
    end
  end

  # Public API routes
  scope "/api", PersonalFinancialWeb do
    pipe_through :api

    get "/health", HealthController, :index
    match :*, "/health", HealthController, :method_not_allowed
    get "/openapi.json", OpenApiController, :show

    get "/auth/config", AuthController, :config
    post "/auth/login", AuthController, :login
    post "/auth/register", AuthController, :register
    post "/auth/verify-email", AuthController, :verify_email
    post "/auth/forgot-password", AuthController, :forgot_password
    post "/auth/reset-password", AuthController, :reset_password
    post "/auth/logout", AuthController, :logout

    # Public guest-accessible shared shopping list endpoints
    get "/shared/shopping-lists/:token", SharedShoppingController, :show
    patch "/shared/shopping-lists/:token/items/:item_id", SharedShoppingController, :patch_item
  end

  # Authenticated, ungated API routes
  scope "/api", PersonalFinancialWeb do
    pipe_through [:api, :authenticated]

    post "/auth/resend-verification", AuthController, :resend_verification
    post "/auth/change-password", AuthController, :change_password
    post "/auth/logout-all", AuthController, :logout_all
    get "/auth/me", AuthController, :me

    get "/account/export", AccountController, :export
    post "/account/delete-confirmation", AccountController, :delete_confirmation
    delete "/account", AccountController, :delete

    get "/profile", ProfileController, :show
    post "/profile", ProfileController, :create
    put "/profile", ProfileController, :update

    get "/preferences", PreferenceController, :show
    put "/preferences", PreferenceController, :update
    patch "/preferences", PreferenceController, :patch

    get "/investor-profile", InvestorProfileController, :show
    put "/investor-profile", InvestorProfileController, :update

    # Phase 2 ungated reads & deletes
    get "/assets", AssetController, :index
    get "/assets/:id", AssetController, :show
    delete "/assets/:id", AssetController, :delete

    get "/assets/:asset_id/valuations", ValuationController, :index
    get "/assets/:asset_id/valuations/:valuation_id", ValuationController, :show
    delete "/assets/:asset_id/valuations/:valuation_id", ValuationController, :delete

    get "/valuations", ValuationController, :all

    get "/expenses", ExpenseController, :index
    get "/expenses/:id", ExpenseController, :show
    delete "/expenses/:id", ExpenseController, :delete

    get "/fx/rates", FxController, :rates
    get "/net-worth", NetWorthController, :show

    # Phase 3 ungated reads & deletes (Shopping)
    get "/stores", StoreController, :index
    get "/stores/:id", StoreController, :show
    delete "/stores/:id", StoreController, :delete

    get "/products", ProductController, :index
    get "/products/:id", ProductController, :show
    delete "/products/:id", ProductController, :delete
    get "/products/:id/prices", ProductController, :prices

    get "/shopping-lists", ShoppingListController, :index
    get "/shopping-lists/:id", ShoppingListController, :show
    post "/shopping-lists/:id/share", ShoppingListController, :share
    delete "/shopping-lists/:id/share", ShoppingListController, :unshare
    delete "/shopping-lists/:id", ShoppingListController, :delete
    delete "/shopping-lists/:shopping_list_id/items/:item_id", ShoppingItemController, :delete

    # Phase 3 Behavioral Nudges (entirely ungated by investor profile)
    get "/nudges", NudgeController, :dashboard
    put "/nudges/goal", NudgeController, :upsert_goal
    post "/nudges/analyze", NudgeController, :analyze
    get "/nudges/history", NudgeController, :history
    post "/nudges/:id/resolve", NudgeController, :resolve

    # Phase 3 Equity Insights (read-only, ungated)
    get "/equities/analyze/batch/default", EquityController, :analyze_default
    get "/equities/analyze/:ticker", EquityController, :analyze
  end

  # Authenticated, investor-profile-gated write routes
  scope "/api", PersonalFinancialWeb do
    pipe_through [:api, :authenticated, :investor_gated]

    post "/assets", AssetController, :create
    put "/assets/:id", AssetController, :update
    patch "/assets/:id", AssetController, :patch

    post "/assets/:asset_id/valuations", ValuationController, :create
    put "/assets/:asset_id/valuations/:valuation_id", ValuationController, :update
    patch "/assets/:asset_id/valuations/:valuation_id", ValuationController, :patch

    post "/expenses", ExpenseController, :create
    put "/expenses/:id", ExpenseController, :update
    patch "/expenses/:id", ExpenseController, :patch

    post "/stores", StoreController, :create
    put "/stores/:id", StoreController, :update
    patch "/stores/:id", StoreController, :patch

    post "/products", ProductController, :create
    put "/products/:id", ProductController, :update
    patch "/products/:id", ProductController, :patch

    post "/shopping-lists", ShoppingListController, :create
    put "/shopping-lists/:id", ShoppingListController, :update
    patch "/shopping-lists/:id", ShoppingListController, :patch
    post "/shopping-lists/:id/complete", ShoppingListController, :complete
    post "/shopping-lists/:id/reopen", ShoppingListController, :reopen
    post "/shopping-lists/:id/duplicate", ShoppingListController, :duplicate

    post "/shopping-lists/:shopping_list_id/items", ShoppingItemController, :create
    put "/shopping-lists/:shopping_list_id/items/:item_id", ShoppingItemController, :update
    patch "/shopping-lists/:shopping_list_id/items/:item_id", ShoppingItemController, :patch
  end
end
