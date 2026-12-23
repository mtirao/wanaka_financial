defmodule PersonalFinancialWeb do
  @moduledoc """
  Web interface entry point for controllers, plugs, and (in Phases 4–5) LiveViews.
  """

  def static_paths, do: ~w(lv-assets)

  def router do
    quote do
      use Phoenix.Router, helpers: false

      import Plug.Conn
      import Phoenix.Controller
      import Phoenix.LiveView.Router
    end
  end

  def controller do
    quote do
      use Phoenix.Controller, formats: [:html, :json]

      import Plug.Conn

      action_fallback PersonalFinancialWeb.FallbackController
    end
  end

  def live_view do
    quote do
      use Phoenix.LiveView,
        layout: {PersonalFinancialWeb.Layouts, :app}

      unquote(html_helpers())
    end
  end

  def live_component do
    quote do
      use Phoenix.LiveComponent

      unquote(html_helpers())
    end
  end

  def html do
    quote do
      use Phoenix.Component

      import Phoenix.Controller, only: [get_csrf_token: 0, view_module: 1, view_template: 1]
      unquote(html_helpers())
    end
  end

  defp html_helpers do
    quote do
      import Phoenix.HTML
      import Phoenix.Component
      import PersonalFinancialWeb.Format
      import PersonalFinancialWeb.Charts
      import PersonalFinancialWeb.ModalComponents

      alias Phoenix.LiveView.JS

      unquote(verified_routes())
    end
  end

  def verified_routes do
    quote do
      use Phoenix.VerifiedRoutes,
        endpoint: PersonalFinancialWeb.Endpoint,
        router: PersonalFinancialWeb.Router,
        statics: PersonalFinancialWeb.static_paths()
    end
  end

  defmacro __using__(which) when is_atom(which) do
    apply(__MODULE__, which, [])
  end
end
