defmodule EquityDashboardWeb.ErrorJSON do
  def render(template, _assigns) do
    %{errorMessage: Phoenix.Controller.status_message_from_template(template)}
  end
end
