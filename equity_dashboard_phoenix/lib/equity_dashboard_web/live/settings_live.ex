defmodule EquityDashboardWeb.SettingsLive do
  use EquityDashboardWeb, :live_view

  alias EquityDashboard.Preferences

  @impl true
  def mount(_params, _session, socket) do
    uid = socket.assigns.current_user.user_id
    prefs = Preferences.get_preferences(uid)

    {:ok,
     socket
     |> assign(:page_title, "Settings · Wanaka Equities")
     |> assign(:current_path, "/settings")
     |> assign(:prefs, prefs)
     |> assign(:form_error, nil)}
  end

  @impl true
  def handle_event("save_settings", params, socket) do
    uid = socket.assigns.current_user.user_id

    case Preferences.update_preferences(uid, params) do
      {:ok, prefs} ->
        {:noreply,
         socket
         |> assign(:prefs, prefs)
         |> assign(:base_currency, prefs.base_currency)
         |> assign(:ai_engine, Preferences.resolved_ai_engine(uid))
         |> assign(:form_error, nil)
         |> put_flash(:info, "Preferences updated and synced with Wanaka Personal Financial.")}

      {:error, msg} ->
        {:noreply, assign(socket, :form_error, msg)}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="mx-auto max-w-2xl space-y-6">
      <div>
        <h1 class="text-2xl font-bold tracking-tight text-slate-900 dark:text-white">Preferences &amp; AI Engine</h1>
        <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">
          Stored in the shared Wanaka preferences table — changes apply to both Equity Intelligence and Wanaka Personal Financial.
        </p>
      </div>

      <div class="rounded-2xl border border-slate-200 bg-white p-6 shadow-xs dark:border-slate-800 dark:bg-slate-900">
        <%= if @form_error do %>
          <div class="mb-4"><.modal_alert tone={:error} message={@form_error} /></div>
        <% end %>

        <form phx-submit="save_settings" class="space-y-5">
          <div>
            <div class="flex h-5 items-center"><label for="pref_currency" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">Base display currency</label></div>
            <select id="pref_currency" name="base_currency" class={modal_select_class()}>
              <%= for curr <- supported_currencies() do %>
                <option value={curr} selected={curr == @prefs.base_currency}>{curr}</option>
              <% end %>
            </select>
          </div>

          <div class="grid gap-4 sm:grid-cols-2">
            <div>
              <div class="flex h-5 items-center"><label for="pref_provider" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">AI Research Provider</label></div>
              <select id="pref_provider" name="equity_ai_provider" class={modal_select_class()}>
                <option value="anthropic" selected={@prefs.equity_ai_provider == "anthropic"}>Anthropic Claude</option>
                <option value="gemini" selected={@prefs.equity_ai_provider == "gemini"}>Google Gemini</option>
                <option value="antigravity" selected={@prefs.equity_ai_provider == "antigravity"}>Antigravity Agent</option>
              </select>
            </div>

            <div>
              <div class="flex h-5 items-center justify-between">
                <label for="pref_model" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">Model override</label>
                <span class="text-[11px] text-slate-400">Optional</span>
              </div>
              <input
                id="pref_model"
                name="equity_ai_model"
                type="text"
                maxlength="80"
                value={@prefs.equity_ai_model || ""}
                placeholder="Default for selected provider"
                class={modal_input_class()}
              />
            </div>
          </div>

          <div class="flex justify-end pt-2">
            <button type="submit" class={modal_primary_button_class()}>
              Save preferences
            </button>
          </div>
        </form>
      </div>
    </div>
    """
  end
end
