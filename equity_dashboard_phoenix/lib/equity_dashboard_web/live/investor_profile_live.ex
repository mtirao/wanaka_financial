defmodule EquityDashboardWeb.InvestorProfileLive do
  use EquityDashboardWeb, :live_view

  alias EquityDashboard.{Events, InvestorProfiles}

  @experience_options [
    %{value: "beginner", label: "Beginner", description: "New to investing or still learning"},
    %{value: "intermediate", label: "Intermediate", description: "Comfortable with stocks & ETFs"},
    %{value: "advanced", label: "Advanced", description: "Experienced through full market cycles"}
  ]

  @reaction_options [
    %{value: "sell_everything", label: "Sell everything", description: "Exit the market to protect capital"},
    %{value: "sell_some", label: "Sell some", description: "Trim risk until volatility calms"},
    %{value: "hold", label: "Hold steady", description: "Stay invested and ride out the drop"},
    %{value: "buy_more", label: "Buy more", description: "Treat lower prices as an opportunity"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    uid = socket.assigns.current_user.user_id
    if connected?(socket), do: Events.subscribe(uid)

    {:ok,
     socket
     |> assign(:page_title, "Investor Profile · Wanaka Equities")
     |> assign(:current_path, "/investor-profile")
     |> assign(:experience_options, @experience_options)
     |> assign(:reaction_options, @reaction_options)
     |> assign(:assessing, false)
     |> assign(:form_error, nil)
     |> load_profile()}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    {:noreply, assign(socket, :assessing, params["assess"] == "1")}
  end

  @impl true
  def handle_info({:eq_user_event, :investor_profile_changed}, socket) do
    {:noreply, load_profile(socket)}
  end

  def handle_info(_, socket), do: {:noreply, socket}

  @impl true
  def handle_event("open_assessment", _params, socket) do
    {:noreply, assign(socket, assessing: true, form_error: nil)}
  end

  def handle_event("close_assessment", _params, socket) do
    {:noreply, assign(socket, assessing: false, form_error: nil)}
  end

  def handle_event("submit_assessment", params, socket) do
    uid = socket.assigns.current_user.user_id

    case InvestorProfiles.assess(uid, params) do
      {:ok, _profile} ->
        {:noreply,
         socket
         |> assign(assessing: false, form_error: nil)
         |> load_profile()
         |> put_flash(:info, "Investor Profile updated and synced with Wanaka Personal Financial.")}

      {:error, msg} ->
        {:noreply, assign(socket, :form_error, msg)}
    end
  end

  defp load_profile(socket) do
    uid = socket.assigns.current_user.user_id

    socket
    |> assign(:investor_profile, InvestorProfiles.get_profile(uid))
    |> assign(:investor_standing, InvestorProfiles.ui_standing(uid))
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="space-y-6">
      <div class="flex flex-wrap items-start justify-between gap-4">
        <div>
          <h1 class="text-2xl font-bold tracking-tight text-slate-900 dark:text-white">Investor Profile</h1>
          <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">
            Shared with Wanaka Personal Financial — shapes your target equity allocation and AI Buy/Sell recommendations.
          </p>
        </div>

        <button
          type="button"
          phx-click="open_assessment"
          class="rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white shadow-xs transition hover:bg-brand-700"
        >
          {if @investor_profile, do: "Retake assessment", else: "Take assessment"}
        </button>
      </div>

      <%= if is_nil(@investor_profile) do %>
        <div class="rounded-2xl border border-dashed border-slate-300 bg-white p-12 text-center dark:border-slate-700 dark:bg-slate-900">
          <h2 class="text-base font-semibold text-slate-900 dark:text-white">Discover your investor profile</h2>
          <p class="mx-auto mt-1.5 max-w-md text-sm text-slate-500 dark:text-slate-400">
            Answer 8 quick questions to unlock your target equity weight, record Buy/Sell trades, and personalize AI research.
          </p>
          <button
            type="button"
            phx-click="open_assessment"
            class="mt-5 rounded-xl bg-brand-600 px-5 py-2.5 text-sm font-semibold text-white hover:bg-brand-700"
          >
            Start assessment
          </button>
        </div>
      <% else %>
        <div class="grid gap-5 lg:grid-cols-2">
          <div class="rounded-2xl border border-slate-200 bg-white p-6 shadow-xs dark:border-slate-800 dark:bg-slate-900">
            <p class="text-xs font-semibold uppercase tracking-wider text-slate-400">Your risk tier</p>
            <div class="mt-2 flex items-baseline justify-between">
              <h2 class="text-3xl font-bold text-slate-900 dark:text-white">
                {tier_label(@investor_profile.risk_tier)}
              </h2>
              <span class="text-sm font-semibold tabular-nums text-brand-600 dark:text-brand-400">
                Score {@investor_profile.risk_score} / 100
              </span>
            </div>
            <div class="mt-5 space-y-3 text-sm">
              <div>
                <div class="flex justify-between">
                  <span class="text-slate-600 dark:text-slate-300">Financial capacity</span>
                  <span class="font-semibold tabular-nums">{@investor_profile.capacity_score}/100</span>
                </div>
                <div class="mt-1 h-2 rounded-full bg-slate-100 dark:bg-slate-800">
                  <div class="h-full rounded-full bg-brand-500" style={"width: #{@investor_profile.capacity_score}%"} />
                </div>
              </div>
              <div>
                <div class="flex justify-between">
                  <span class="text-slate-600 dark:text-slate-300">Risk tolerance</span>
                  <span class="font-semibold tabular-nums">{@investor_profile.tolerance_score}/100</span>
                </div>
                <div class="mt-1 h-2 rounded-full bg-slate-100 dark:bg-slate-800">
                  <div class="h-full rounded-full bg-sky-500" style={"width: #{@investor_profile.tolerance_score}%"} />
                </div>
              </div>
            </div>
            <p class="mt-4 text-xs text-slate-500 dark:text-slate-400">
              Last updated {format_date(@investor_profile.updated_at)}
            </p>
          </div>

          <div class="rounded-2xl border border-slate-200 bg-white p-6 shadow-xs dark:border-slate-800 dark:bg-slate-900">
            <p class="text-xs font-semibold uppercase tracking-wider text-slate-400">Target Allocation</p>
            <div class="mt-4 space-y-3 text-sm">
              <%= for {label, pct, color} <- [
                {"Equities", @investor_profile.equities_pct, "bg-brand-500"},
                {"Fixed Income", @investor_profile.fixed_income_pct, "bg-sky-500"},
                {"Alternatives", @investor_profile.alternatives_pct, "bg-violet-500"},
                {"Cash", @investor_profile.cash_pct, "bg-slate-400"}
              ] do %>
                <div>
                  <div class="flex justify-between">
                    <span class="font-medium text-slate-700 dark:text-slate-200">{label}</span>
                    <span class="font-semibold tabular-nums">{pct}%</span>
                  </div>
                  <div class="mt-1 h-2 rounded-full bg-slate-100 dark:bg-slate-800">
                    <div class={["h-full rounded-full", color]} style={"width: #{pct}%"} />
                  </div>
                </div>
              <% end %>
            </div>
          </div>
        </div>
      <% end %>

      <%= if @assessing do %>
        <% cur_exp = if @investor_profile, do: @investor_profile.experience_level, else: "intermediate" %>
        <% cur_react = if @investor_profile, do: @investor_profile.market_drop_reaction, else: "hold" %>
        <.modal_sheet
          id="investor-assessment-modal"
          title={if @investor_profile, do: "Retake Investor Risk Assessment", else: "Investor Risk Assessment"}
          subtitle="Updates are saved directly to your shared Wanaka Personal Financial profile."
          icon={:shield}
          tone={:brand}
          size={:xl}
          on_close="close_assessment"
          form_submit="submit_assessment"
        >
          <%= if @form_error do %>
            <.modal_alert tone={:error} message={@form_error} />
          <% end %>

          <section class="space-y-4">
            <h3 class="text-sm font-semibold text-slate-900 dark:text-white">1. Financial capacity</h3>
            <div class="grid gap-4 sm:grid-cols-2">
              <div>
                <div class="flex h-5 items-center"><label for="inv_horizon" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">Horizon (years)</label></div>
                <input id="inv_horizon" name="time_horizon_years" type="number" min="1" max="60" required value={if @investor_profile, do: @investor_profile.time_horizon_years, else: 10} class={modal_input_class()} />
              </div>
              <div>
                <div class="flex h-5 items-center"><label for="inv_ef" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">Emergency fund (months)</label></div>
                <input id="inv_ef" name="emergency_fund_months" type="number" min="0" max="120" required value={if @investor_profile, do: @investor_profile.emergency_fund_months, else: 6} class={modal_input_class()} />
              </div>
            </div>

            <div class="grid gap-4 sm:grid-cols-[1fr_1fr_7rem]">
              <div>
                <div class="flex h-5 items-center"><label for="inv_amt" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">Investable amount</label></div>
                <input id="inv_amt" name="investable_amount" type="number" step="0.01" min="1" required value={if @investor_profile, do: Decimal.to_string(@investor_profile.investable_amount), else: "10000"} class={modal_input_class()} />
              </div>
              <div>
                <div class="flex h-5 items-center"><label for="inv_monthly" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">Monthly contribution</label></div>
                <input id="inv_monthly" name="monthly_contribution" type="number" step="0.01" min="0" required value={if @investor_profile, do: Decimal.to_string(@investor_profile.monthly_contribution), else: "500"} class={modal_input_class()} />
              </div>
              <div>
                <div class="flex h-5 items-center"><label for="inv_curr" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">Currency</label></div>
                <select id="inv_curr" name="currency" class={modal_select_class()}>
                  <%= for curr <- supported_currencies() do %>
                    <option value={curr} selected={curr == (if @investor_profile, do: @investor_profile.currency, else: @base_currency)}>{curr}</option>
                  <% end %>
                </select>
              </div>
            </div>
          </section>

          <section class="space-y-4 border-t border-slate-100 pt-5 dark:border-slate-800">
            <h3 class="text-sm font-semibold text-slate-900 dark:text-white">2. Risk tolerance</h3>

            <div class="grid gap-2 sm:grid-cols-3">
              <%= for opt <- @experience_options do %>
                <label class="cursor-pointer">
                  <input type="radio" name="experience_level" value={opt.value} checked={opt.value == cur_exp} class="peer sr-only" />
                  <span class="flex h-full flex-col gap-0.5 rounded-xl border border-slate-200 px-3 py-2.5 text-sm transition peer-checked:border-brand-500 peer-checked:bg-brand-50 dark:border-slate-800 dark:peer-checked:bg-emerald-950/40">
                    <span class="font-medium text-slate-900 dark:text-white">{opt.label}</span>
                    <span class="text-xs text-slate-500 dark:text-slate-400">{opt.description}</span>
                  </span>
                </label>
              <% end %>
            </div>

            <div class="grid gap-2 sm:grid-cols-2">
              <%= for opt <- @reaction_options do %>
                <label class="cursor-pointer">
                  <input type="radio" name="market_drop_reaction" value={opt.value} checked={opt.value == cur_react} class="peer sr-only" />
                  <span class="flex h-full flex-col gap-0.5 rounded-xl border border-slate-200 px-3 py-2.5 text-sm transition peer-checked:border-brand-500 peer-checked:bg-brand-50 dark:border-slate-800 dark:peer-checked:bg-emerald-950/40">
                    <span class="font-medium text-slate-900 dark:text-white">{opt.label}</span>
                    <span class="text-xs text-slate-500 dark:text-slate-400">{opt.description}</span>
                  </span>
                </label>
              <% end %>
            </div>

            <div>
              <div class="flex h-5 items-center"><label for="inv_loss" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">Max acceptable yearly loss (%)</label></div>
              <input id="inv_loss" name="max_acceptable_loss_pct" type="number" min="0" max="100" required value={if @investor_profile, do: @investor_profile.max_acceptable_loss_pct, else: 20} class={modal_input_class()} />
            </div>

            <label class="flex cursor-pointer items-center justify-between gap-3 rounded-xl border border-slate-200 bg-white px-4 py-3 dark:border-slate-800 dark:bg-slate-950/50">
              <div>
                <p class="text-sm font-medium text-slate-900 dark:text-white">Prefer sustainable (ESG) companies</p>
                <p class="text-xs text-slate-500 dark:text-slate-400">Factored into AI company research assessments.</p>
              </div>
              <input type="checkbox" name="esg_preference" value="true" checked={if @investor_profile, do: @investor_profile.esg_preference, else: false} class="size-4 rounded border-slate-300 text-brand-600" />
            </label>
          </section>

          <:footer>
            <button type="button" phx-click="close_assessment" class={modal_cancel_button_class()}>Cancel</button>
            <button type="submit" class={modal_primary_button_class()}>Save profile</button>
          </:footer>
        </.modal_sheet>
      <% end %>
    </div>
    """
  end
end
