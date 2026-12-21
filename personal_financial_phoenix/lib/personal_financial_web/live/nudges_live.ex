defmodule PersonalFinancialWeb.NudgesLive do
  @moduledoc """
  Behavioral Nudges & North Star Savings Goal LiveView (`/nudges`).
  Entirely ungated by the investor profile yearly review policy, with real-time
  PubSub sync across sessions.
  """
  use PersonalFinancialWeb, :live_view

  alias PersonalFinancial.{Events, Expenses, Nudges}
  alias PersonalFinancial.Nudges.Analysis

  @impl true
  def mount(_params, _session, socket) do
    uid = socket.assigns.current_user.user_id
    if connected?(socket), do: Events.subscribe(uid)

    {:ok,
     socket
     |> assign(:page_title, "Behavioral Nudges · Wanaka")
     |> assign(:current_path, "/nudges")
     |> assign(:show_goal_modal, false)
     |> assign(:goal_categories, Analysis.default_impulsive_categories())
     |> assign(:modal_error, nil)
     |> assign(:analysis_result, nil)
     |> assign(:analysis_error, nil)
     |> assign(:lookback_days, 90)
     |> load_dashboard()}
  end

  @impl true
  def handle_info({:user_event, event}, socket)
      when event in [:nudges_changed, :expenses_changed, :preferences_changed] do
    {:noreply, load_dashboard(socket)}
  end

  def handle_info({:user_event, _}, socket), do: {:noreply, socket}

  @impl true
  def handle_event("open_goal_modal", _params, socket) do
    cats =
      case socket.assigns.dashboard.goal do
        %{targetCategories: list} when is_list(list) and list != [] -> list
        _ -> Analysis.default_impulsive_categories()
      end

    {:noreply, assign(socket, show_goal_modal: true, goal_categories: cats, modal_error: nil)}
  end

  def handle_event("close_goal_modal", _params, socket) do
    {:noreply, assign(socket, show_goal_modal: false, modal_error: nil)}
  end

  def handle_event("toggle_goal_category", %{"category" => cat}, socket) do
    curr = socket.assigns.goal_categories

    updated =
      if cat in curr do
        List.delete(curr, cat)
      else
        curr ++ [cat]
      end

    {:noreply, assign(socket, :goal_categories, updated)}
  end

  def handle_event("save_goal", params, socket) do
    uid = socket.assigns.current_user.user_id

    with {:ok, target} <- parse_req_float(params["target_amount"], "Target amount"),
         {:ok, current} <- parse_opt_float(params["current_amount"], "Current saved") do
      payload = %{
        "goalName" => params["goal_name"] || "",
        "targetAmount" => target,
        "currentAmount" => current,
        "currency" => params["currency"] || socket.assigns.base_currency,
        "targetCategories" => socket.assigns.goal_categories,
        "notificationsEnabled" => params["notifications_enabled"] in ["true", "on", "1", true]
      }

      case Nudges.upsert_goal(uid, payload) do
        {:ok, _goal} ->
          {:noreply,
           socket
           |> assign(show_goal_modal: false, modal_error: nil)
           |> put_flash(:info, "Savings goal saved.")
           |> load_dashboard()}

        {:error, :validation, fields} ->
          {:noreply, assign(socket, :modal_error, Enum.map_join(fields, " · ", fn {k, v} -> "#{k}: #{v}" end))}

        {:error, :bad_request, msg} ->
          {:noreply, assign(socket, :modal_error, msg)}
      end
    else
      {:error, msg} -> {:noreply, assign(socket, :modal_error, msg)}
    end
  end

  def handle_event("set_lookback", %{"days" => raw_days}, socket) do
    days =
      case Integer.parse(raw_days) do
        {n, ""} when n in [30, 90, 180] -> n
        _ -> 90
      end

    {:noreply, assign(socket, :lookback_days, days)}
  end

  def handle_event("run_analysis", _params, socket) do
    uid = socket.assigns.current_user.user_id

    case Nudges.analyze(uid, 0, socket.assigns.lookback_days) do
      {:ok, result} ->
        {:noreply,
         socket
         |> assign(analysis_result: result, analysis_error: nil)
         |> put_flash(:info, "Spending window analyzed and nudge logged.")
         |> load_dashboard()}

      {:error, _, _, msg} ->
        {:noreply, assign(socket, analysis_error: msg, analysis_result: nil)}
    end
  end

  def handle_event("resolve_nudge", %{"id" => id, "outcome" => outcome}, socket)
      when outcome in ~w(avoided spent dismissed) do
    uid = socket.assigns.current_user.user_id

    case Nudges.resolve(uid, id, %{"outcome" => outcome}) do
      {:ok, _} ->
        msg =
          case outcome do
            "avoided" -> "Nice win! Rescued cash credited to your North Star goal."
            "spent" -> "Logged as spent."
            "dismissed" -> "Nudge dismissed."
          end

        {:noreply, socket |> put_flash(:info, msg) |> load_dashboard()}

      {:error, _, _, msg} ->
        {:noreply, put_flash(socket, :error, msg)}
    end
  end

  defp load_dashboard(socket) do
    uid = socket.assigns.current_user.user_id
    assign(socket, :dashboard, Nudges.get_dashboard(uid))
  end

  defp parse_req_float(raw, label) when is_binary(raw) do
    case Float.parse(String.trim(raw)) do
      {n, ""} when n > 0 -> {:ok, n}
      _ -> {:error, "#{label} must be a positive number."}
    end
  end

  defp parse_req_float(_, label), do: {:error, "#{label} is required."}

  defp parse_opt_float(nil, _label), do: {:ok, nil}

  defp parse_opt_float(raw, label) when is_binary(raw) do
    case String.trim(raw) do
      "" ->
        {:ok, nil}

      t ->
        case Float.parse(t) do
          {n, ""} when n >= 0 -> {:ok, n}
          _ -> {:error, "#{label} must be 0 or greater."}
        end
    end
  end

  defp num_str(nil), do: ""
  defp num_str(v), do: :erlang.float_to_binary(to_float(v), decimals: 2)

  defp format_hhmm(h, m) do
    "#{String.pad_leading(Integer.to_string(h), 2, "0")}:#{String.pad_leading(Integer.to_string(m), 2, "0")}"
  end

  defp outcome_badge("avoided"), do: "bg-emerald-50 text-emerald-700 dark:bg-emerald-950/60 dark:text-emerald-300"
  defp outcome_badge("spent"), do: "bg-rose-50 text-rose-700 dark:bg-rose-950/60 dark:text-rose-300"
  defp outcome_badge("dismissed"), do: "bg-slate-100 text-slate-600 dark:bg-slate-800 dark:text-slate-300"
  defp outcome_badge(_), do: "bg-amber-50 text-amber-700 dark:bg-amber-950/60 dark:text-amber-300"

  @impl true
  def render(assigns) do
    ~H"""
    <div class="space-y-6">
      <div class="flex flex-wrap items-center justify-between gap-4">
        <div>
          <h1 class="text-2xl font-bold tracking-tight text-slate-900 dark:text-white">Behavioral Nudges</h1>
          <p class="mt-0.5 text-sm text-slate-500 dark:text-slate-400">
            Detect impulsive spending windows and redirect rescued cash toward your North Star goal.
          </p>
        </div>

        <button
          type="button"
          phx-click="open_goal_modal"
          class="rounded-xl bg-brand-600 px-4 py-2.5 text-sm font-semibold text-white shadow-xs hover:bg-brand-700"
        >
          {if @dashboard.goal, do: "Edit North Star goal", else: "+ Set North Star goal"}
        </button>
      </div>

      <!-- North Star Goal Card -->
      <%= if goal = @dashboard.goal do %>
        <div class="rounded-2xl border border-slate-200 bg-white p-6 shadow-xs dark:border-slate-800 dark:bg-slate-900">
          <div class="flex flex-wrap items-start justify-between gap-4">
            <div>
              <p class="text-xs font-semibold uppercase tracking-wider text-brand-600 dark:text-brand-400">North Star Goal</p>
              <h2 class="mt-1 text-xl font-bold text-slate-900 dark:text-white">{goal.goalName}</h2>
              <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">
                {format_money(goal.currentAmount, goal.currency)} of {format_money(goal.targetAmount, goal.currency)}
                · Rescued via nudges: <strong class="text-emerald-600 dark:text-emerald-400">{format_money(goal.rescuedCashTotal, goal.currency)}</strong>
              </p>
            </div>
            <span class="rounded-full bg-brand-50 px-3 py-1 text-sm font-bold text-brand-700 dark:bg-brand-500/15 dark:text-brand-300">
              {goal.progressPct}%
            </span>
          </div>

          <div class="mt-4 h-3 w-full overflow-hidden rounded-full bg-slate-100 dark:bg-slate-800">
            <div class="h-full rounded-full bg-gradient-to-r from-brand-500 to-sky-500 transition-all" style={"width: #{goal.progressPct}%"}></div>
          </div>

          <div class="mt-4 flex flex-wrap items-center gap-2 text-xs text-slate-500 dark:text-slate-400">
            <span>Monitored:</span>
            <%= for cat <- goal.targetCategories do %>
              <span class="rounded-full bg-slate-100 px-2.5 py-0.5 font-medium text-slate-700 dark:bg-slate-800 dark:text-slate-300">
                {category_emoji(cat)} {category_label(cat)}
              </span>
            <% end %>
          </div>
        </div>
      <% else %>
        <div class="rounded-2xl border border-dashed border-slate-300 bg-white p-6 text-center dark:border-slate-700 dark:bg-slate-900">
          <p class="text-sm text-slate-600 dark:text-slate-400">
            Set a North Star savings goal so avoided impulse spends visibly fuel something meaningful.
          </p>
          <button
            type="button"
            phx-click="open_goal_modal"
            class="mt-4 rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white hover:bg-brand-700"
          >
            Create North Star goal
          </button>
        </div>
      <% end %>

      <!-- Stats Strip -->
      <div class="grid gap-4 sm:grid-cols-4">
        <div class="rounded-2xl border border-slate-200 bg-white p-5 shadow-xs dark:border-slate-800 dark:bg-slate-900">
          <p class="text-xs font-semibold uppercase tracking-wider text-slate-400">Rescued cash</p>
          <p class="mt-1.5 text-2xl font-bold text-emerald-600 dark:text-emerald-400">
            {format_money(@dashboard.stats.rescuedCashTotal, @dashboard.stats.currency)}
          </p>
        </div>
        <div class="rounded-2xl border border-slate-200 bg-white p-5 shadow-xs dark:border-slate-800 dark:bg-slate-900">
          <p class="text-xs font-semibold uppercase tracking-wider text-slate-400">Avoidance rate</p>
          <p class="mt-1.5 text-2xl font-bold text-slate-900 dark:text-white">{@dashboard.stats.avoidanceRatePct}%</p>
        </div>
        <div class="rounded-2xl border border-slate-200 bg-white p-5 shadow-xs dark:border-slate-800 dark:bg-slate-900">
          <p class="text-xs font-semibold uppercase tracking-wider text-slate-400">Avoided / Spent</p>
          <p class="mt-1.5 text-2xl font-bold text-slate-900 dark:text-white">
            {@dashboard.stats.avoidedCount} / {@dashboard.stats.spentCount}
          </p>
        </div>
        <div class="rounded-2xl border border-slate-200 bg-white p-5 shadow-xs dark:border-slate-800 dark:bg-slate-900">
          <p class="text-xs font-semibold uppercase tracking-wider text-slate-400">Pending nudges</p>
          <p class="mt-1.5 text-2xl font-bold text-amber-600 dark:text-amber-400">{@dashboard.stats.pendingCount}</p>
        </div>
      </div>

      <!-- Pattern Analyzer -->
      <div class="rounded-2xl border border-slate-200 bg-white p-6 shadow-xs dark:border-slate-800 dark:bg-slate-900">
        <div class="flex flex-wrap items-center justify-between gap-4">
          <div>
            <h2 class="text-base font-semibold text-slate-900 dark:text-white">Spending window analyzer</h2>
            <p class="mt-0.5 text-sm text-slate-500 dark:text-slate-400">
              Scan your recent expenses to find your highest-risk day and hour for impulse spending.
            </p>
          </div>
          <div class="flex flex-wrap items-center gap-2">
            <div class="inline-flex rounded-xl border border-slate-200 bg-slate-50 p-1 dark:border-slate-800 dark:bg-slate-950">
              <%= for days <- [30, 90, 180] do %>
                <button
                  type="button"
                  phx-click="set_lookback"
                  phx-value-days={days}
                  class={[
                    "rounded-lg px-2.5 py-1 text-xs font-semibold",
                    @lookback_days == days && "bg-white text-slate-900 shadow-xs dark:bg-slate-800 dark:text-white",
                    @lookback_days != days && "text-slate-500 dark:text-slate-400"
                  ]}
                >
                  {days}d
                </button>
              <% end %>
            </div>
            <button
              type="button"
              phx-click="run_analysis"
              class="rounded-xl bg-slate-900 px-4 py-2 text-sm font-semibold text-white hover:bg-slate-800 dark:bg-brand-600 dark:hover:bg-brand-700"
            >
              Analyze spending
            </button>
          </div>
        </div>

        <%= if @analysis_error do %>
          <div class="mt-4 rounded-xl border border-amber-200 bg-amber-50 px-4 py-3 text-sm text-amber-900 dark:border-amber-900/60 dark:bg-amber-950/40 dark:text-amber-200">
            {@analysis_error}
          </div>
        <% end %>

        <%= if res = @analysis_result do %>
          <div class="mt-4 rounded-xl border border-emerald-200 bg-emerald-50/70 p-4 dark:border-emerald-900/60 dark:bg-emerald-950/30">
            <p class="text-sm font-semibold text-emerald-900 dark:text-emerald-200">{res.suggestedMessage}</p>
            <p class="mt-1 text-xs text-emerald-800/80 dark:text-emerald-300/80">
              Peak risk: {res.criticalDay} ~{format_hhmm(res.averageCriticalHour, 0)} · {category_label(res.criticalCategory)}
              · Preventive trigger: {res.triggerTime.day} {format_hhmm(res.triggerTime.hour, res.triggerTime.minute)}
              · Est. savings: {format_money(res.estimatedSavings, res.currency)}
            </p>
          </div>
        <% end %>
      </div>

      <!-- Recent Nudges -->
      <div class="overflow-hidden rounded-2xl border border-slate-200 bg-white shadow-xs dark:border-slate-800 dark:bg-slate-900">
        <div class="border-b border-slate-200 px-5 py-4 dark:border-slate-800">
          <h2 class="text-base font-semibold text-slate-900 dark:text-white">Recent nudges</h2>
        </div>

        <%= if @dashboard.recentNudges == [] do %>
          <div class="p-8 text-center text-sm text-slate-500 dark:text-slate-400">
            No nudges logged yet. Run the spending window analyzer once you have recorded a few expenses.
          </div>
        <% else %>
          <div class="divide-y divide-slate-200 dark:divide-slate-800">
            <%= for n <- @dashboard.recentNudges do %>
              <div class="flex flex-wrap items-start justify-between gap-4 px-5 py-4">
                <div class="min-w-0 flex-1">
                  <div class="flex flex-wrap items-center gap-2">
                    <span class={["rounded-full px-2.5 py-0.5 text-xs font-semibold", outcome_badge(n.outcome)]}>
                      {String.capitalize(n.outcome)}
                    </span>
                    <span class="text-xs font-medium text-slate-500 dark:text-slate-400">
                      {category_emoji(n.criticalCategory)} {category_label(n.criticalCategory)} · {n.criticalDay}
                    </span>
                    <span class="text-xs text-slate-400">
                      Est. {format_money(n.estimatedSaved, n.currency)}
                    </span>
                  </div>
                  <p class="mt-1.5 text-sm text-slate-800 dark:text-slate-200">{n.nudgeMessage}</p>
                </div>

                <%= if n.outcome == "pending" do %>
                  <div class="flex flex-wrap items-center gap-2">
                    <button
                      type="button"
                      phx-click="resolve_nudge"
                      phx-value-id={n.id}
                      phx-value-outcome="avoided"
                      class="rounded-lg bg-emerald-600 px-3 py-1.5 text-xs font-semibold text-white hover:bg-emerald-700"
                    >
                      I avoided it
                    </button>
                    <button
                      type="button"
                      phx-click="resolve_nudge"
                      phx-value-id={n.id}
                      phx-value-outcome="spent"
                      class="rounded-lg border border-rose-200 px-3 py-1.5 text-xs font-medium text-rose-600 hover:bg-rose-50 dark:border-rose-900/60 dark:text-rose-400"
                    >
                      I spent it
                    </button>
                    <button
                      type="button"
                      phx-click="resolve_nudge"
                      phx-value-id={n.id}
                      phx-value-outcome="dismissed"
                      class="rounded-lg px-2.5 py-1.5 text-xs font-medium text-slate-500 hover:bg-slate-100 dark:text-slate-400 dark:hover:bg-slate-800"
                    >
                      Dismiss
                    </button>
                  </div>
                <% end %>
              </div>
            <% end %>
          </div>
        <% end %>
      </div>

      <!-- Goal Setup Modal -->
      <%= if @show_goal_modal do %>
        <div class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4 backdrop-blur-xs">
          <div class="max-h-[90vh] w-full max-w-lg overflow-y-auto rounded-2xl border border-slate-200 bg-white p-6 shadow-xl dark:border-slate-800 dark:bg-slate-900">
            <div class="flex items-center justify-between">
              <h2 class="text-lg font-semibold text-slate-900 dark:text-white">North Star Savings Goal</h2>
              <button type="button" phx-click="close_goal_modal" class="rounded-lg px-2 py-1 text-sm text-slate-400">✕</button>
            </div>
            <%= if @modal_error do %>
              <div class="mt-4 rounded-xl border border-rose-200 bg-rose-50 px-3.5 py-2.5 text-sm text-rose-800 dark:border-rose-900/60 dark:bg-rose-950/40 dark:text-rose-200">{@modal_error}</div>
            <% end %>

            <form phx-submit="save_goal" class="mt-5 space-y-4">
              <div>
                <label for="goal_name" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Goal name</label>
                <input
                  id="goal_name"
                  name="goal_name"
                  type="text"
                  required
                  maxlength="80"
                  placeholder="e.g. Tokyo trip, Emergency fund"
                  value={if @dashboard.goal, do: @dashboard.goal.goalName, else: ""}
                  class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                />
              </div>

              <div class="grid gap-4 sm:grid-cols-3">
                <div>
                  <label for="goal_target" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Target</label>
                  <input
                    id="goal_target"
                    name="target_amount"
                    type="number"
                    step="0.01"
                    min="0.01"
                    required
                    value={if @dashboard.goal, do: num_str(@dashboard.goal.targetAmount), else: ""}
                    class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                  />
                </div>
                <div>
                  <label for="goal_current" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Current saved</label>
                  <input
                    id="goal_current"
                    name="current_amount"
                    type="number"
                    step="0.01"
                    min="0"
                    value={if @dashboard.goal, do: num_str(@dashboard.goal.currentAmount), else: "0.00"}
                    class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                  />
                </div>
                <div>
                  <label for="goal_currency" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Currency</label>
                  <select id="goal_currency" name="currency" class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white">
                    <%= for curr <- supported_currencies() do %>
                      <option value={curr} selected={curr == (if @dashboard.goal, do: @dashboard.goal.currency, else: @base_currency)}>{curr}</option>
                    <% end %>
                  </select>
                </div>
              </div>

              <div>
                <p class="text-sm font-medium text-slate-700 dark:text-slate-300">Monitored categories</p>
                <div class="mt-2 flex flex-wrap gap-2">
                  <%= for cat <- Expenses.categories() do %>
                    <% active? = cat in @goal_categories %>
                    <button
                      type="button"
                      phx-click="toggle_goal_category"
                      phx-value-category={cat}
                      class={[
                        "rounded-full border px-3 py-1 text-xs font-medium transition-colors",
                        active? && "border-brand-500 bg-brand-50 text-brand-700 dark:bg-brand-500/15 dark:text-brand-300",
                        !active? && "border-slate-200 text-slate-600 dark:border-slate-700 dark:text-slate-400"
                      ]}
                    >
                      {category_emoji(cat)} {category_label(cat)}
                    </button>
                  <% end %>
                </div>
              </div>

              <label class="flex items-center gap-2 text-sm text-slate-700 dark:text-slate-300">
                <input
                  type="checkbox"
                  name="notifications_enabled"
                  value="true"
                  checked={if @dashboard.goal, do: @dashboard.goal.notificationsEnabled, else: true}
                  class="rounded border-slate-300 text-brand-600"
                />
                Enable preventive nudge reminders
              </label>

              <div class="flex justify-end gap-2 pt-2">
                <button type="button" phx-click="close_goal_modal" class="rounded-xl border border-slate-300 px-4 py-2 text-sm font-medium text-slate-700 dark:border-slate-700 dark:text-slate-200">Cancel</button>
                <button type="submit" class="rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white hover:bg-brand-700">Save goal</button>
              </div>
            </form>
          </div>
        </div>
      <% end %>
    </div>
    """
  end
end
