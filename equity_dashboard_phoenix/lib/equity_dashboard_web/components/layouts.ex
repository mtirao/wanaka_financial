defmodule EquityDashboardWeb.Layouts do
  use EquityDashboardWeb, :html

  embed_templates "layouts/*"

  attr :to, :string, required: true
  attr :label, :string, required: true
  attr :current_path, :string, required: true

  def nav_item(assigns) do
    active? =
      if assigns.to == "/" do
        assigns.current_path == "/"
      else
        String.starts_with?(assigns.current_path, assigns.to)
      end

    assigns = assign(assigns, :active?, active?)

    ~H"""
    <.link
      navigate={@to}
      class={[
        "whitespace-nowrap rounded-lg px-3 py-1.5 text-sm font-medium transition-colors",
        @active? && "bg-brand-50 text-brand-700 dark:bg-brand-500/15 dark:text-brand-300",
        !@active? && "text-slate-600 hover:bg-slate-100 hover:text-slate-900 dark:text-slate-300 dark:hover:bg-slate-800 dark:hover:text-white"
      ]}
    >
      {@label}
    </.link>
    """
  end
end
