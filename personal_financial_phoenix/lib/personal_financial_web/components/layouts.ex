defmodule PersonalFinancialWeb.Layouts do
  @moduledoc """
  Root document layout (`root.html.heex`) and authenticated application shell
  (`app.html.heex`) matching the emerald→sky Wanaka Personal Financial design.
  """
  use PersonalFinancialWeb, :html

  embed_templates "layouts/*"

  attr :current_path, :string, default: ""
  attr :to, :string, required: true
  attr :label, :string, required: true
  attr :external, :boolean, default: false

  def nav_item(assigns) do
    active? = assigns.current_path == assigns.to or String.starts_with?(assigns.current_path, assigns.to <> "/")

    assigns = assign(assigns, :active?, active?)

    ~H"""
    <%= if @external do %>
      <a
        href={@to}
        class={[
          "rounded-lg px-3 py-2 text-sm font-medium transition-colors",
          @active? && "bg-slate-100 text-slate-900 dark:bg-slate-800 dark:text-white",
          !@active? && "text-slate-500 hover:text-slate-900 dark:text-slate-400 dark:hover:text-white"
        ]}
      >
        {@label}
      </a>
    <% else %>
      <.link
        navigate={@to}
        class={[
          "rounded-lg px-3 py-2 text-sm font-medium transition-colors",
          @active? && "bg-slate-100 text-slate-900 dark:bg-slate-800 dark:text-white",
          !@active? && "text-slate-500 hover:text-slate-900 dark:text-slate-400 dark:hover:text-white"
        ]}
      >
        {@label}
      </.link>
    <% end %>
    """
  end
end
