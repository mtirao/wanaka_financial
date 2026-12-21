defmodule PersonalFinancialWeb.OverviewLive do
  @moduledoc """
  Authenticated Overview Dashboard (`/overview`):
  Net Worth hero, 3M / 1Y / All history SVG chart, base currency selector,
  Assets/Debts/Expenses cards, and category breakdown bars.
  """
  use PersonalFinancialWeb, :live_view

  alias PersonalFinancial.{Events, NetWorth, Preferences}
  alias PersonalFinancialWeb.LiveAuth

  @impl true
  def mount(_params, _session, socket) do
    uid = socket.assigns.current_user.user_id
    if connected?(socket), do: Events.subscribe(uid)

    socket =
      socket
      |> assign(page_title: "Overview · Wanaka", current_path: "/overview", range: "all")
      |> load_summary()

    {:ok, socket}
  end

  @impl true
  def handle_info({:user_event, event}, socket)
      when event in [:holdings_changed, :expenses_changed, :preferences_changed, :investor_profile_changed] do
    uid = socket.assigns.current_user.user_id
    base_currency = Preferences.get_preferences(uid).baseCurrency

    {:noreply,
     socket
     |> assign(:base_currency, base_currency)
     |> assign(:investor_standing, LiveAuth.compute_ui_standing(uid))
     |> load_summary()}
  end

  def handle_info({:user_event, _}, socket), do: {:noreply, socket}

  @impl true
  def handle_event("select_range", %{"range" => range}, socket) when range in ["3m", "1y", "all"] do
    {:noreply, socket |> assign(:range, range) |> compute_chart_points()}
  end

  def handle_event("change_currency", %{"base_currency" => currency}, socket) do
    uid = socket.assigns.current_user.user_id

    case Preferences.put_preferences(uid, %{"baseCurrency" => currency}) do
      {:ok, %{baseCurrency: saved}} ->
        {:noreply, socket |> assign(:base_currency, saved) |> load_summary()}

      _ ->
        {:noreply, put_flash(socket, :error, "Could not update base currency.")}
    end
  end

  defp load_summary(socket) do
    uid = socket.assigns.current_user.user_id
    currency = socket.assigns.base_currency
    summary = NetWorth.get_summary(uid, currency)

    socket
    |> assign(:summary, summary)
    |> compute_chart_points()
  end

  defp compute_chart_points(socket) do
    history = socket.assigns.summary.history
    range = socket.assigns.range

    filtered =
      case range do
        "all" ->
          history

        "3m" ->
          filter_since(history, Date.add(Date.utc_today(), -90))

        "1y" ->
          filter_since(history, Date.add(Date.utc_today(), -365))
      end

    chart_points = Enum.map(filtered, fn p -> %{date: p.date, value: p.netWorth} end)

    delta =
      case filtered do
        [first | _] when length(filtered) >= 2 ->
          last = List.last(filtered)
          Float.round(last.netWorth - first.netWorth, 2)

        _ ->
          nil
      end

    socket
    |> assign(:chart_points, chart_points)
    |> assign(:range_delta, delta)
  end

  defp filter_since(history, cutoff_date) do
    cutoff_iso = Date.to_iso8601(cutoff_date)
    {before, after_or_on} = Enum.split_while(history, &(&1.date < cutoff_iso))

    case {List.last(before), after_or_on} do
      {nil, pts} -> pts
      {carry, pts} -> [%{carry | date: cutoff_iso} | pts]
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="space-y-6">
      <div class="flex flex-wrap items-center justify-between gap-4">
        <div>
          <h1 class="text-2xl font-bold tracking-tight text-slate-900 dark:text-white">Overview</h1>
          <p class="mt-0.5 text-sm text-slate-500 dark:text-slate-400">
            Net worth summary in {@base_currency}
            <%= if @summary.asOf do %>
              · as of {format_date(@summary.asOf)}
            <% end %>
          </p>
        </div>

        <form id="currency-selector-form" phx-change="change_currency" class="flex items-center gap-2">
          <label for="base_currency" class="text-xs font-medium text-slate-500 dark:text-slate-400">Currency</label>
          <select
            id="base_currency"
            name="base_currency"
            class="rounded-xl border border-slate-200 bg-white px-3 py-1.5 text-sm font-medium text-slate-800 shadow-xs focus:border-brand-500 focus:outline-none dark:border-slate-700 dark:bg-slate-900 dark:text-slate-100"
          >
            <%= for curr <- supported_currencies() do %>
              <option value={curr} selected={curr == @base_currency}>{curr}</option>
            <% end %>
          </select>
        </form>
      </div>

      <%= if @summary.missingRates != [] do %>
        <div class="rounded-xl border border-amber-200 bg-amber-50 px-4 py-3 text-sm text-amber-900 dark:border-amber-900/60 dark:bg-amber-950/40 dark:text-amber-200">
          Missing exchange rates for: <strong>{Enum.join(@summary.missingRates, ", ")}</strong>. Items in those currencies are excluded from totals.
        </div>
      <% end %>

      <!-- Net worth hero & history chart -->
      <div class="rounded-2xl border border-slate-200 bg-white p-6 shadow-xs dark:border-slate-800 dark:bg-slate-900">
        <div class="flex flex-wrap items-start justify-between gap-4">
          <div>
            <p class="text-xs font-semibold uppercase tracking-wider text-slate-400">Net worth</p>
            <p class="mt-1 text-3xl font-bold tracking-tight text-slate-900 dark:text-white sm:text-4xl">
              {format_money(@summary.netWorth, @base_currency)}
            </p>
            <%= if @range_delta do %>
              <p class={[
                "mt-1 text-sm font-medium",
                @range_delta >= 0 && "text-emerald-600 dark:text-emerald-400",
                @range_delta < 0 && "text-rose-600 dark:text-rose-400"
              ]}>
                {if @range_delta >= 0, do: "+", else: ""}{format_money(@range_delta, @base_currency)} over selected range
              </p>
            <% end %>
          </div>

          <div class="inline-flex rounded-xl border border-slate-200 bg-slate-50 p-1 dark:border-slate-800 dark:bg-slate-950">
            <%= for {key, label} <- [{"3m", "3M"}, {"1y", "1Y"}, {"all", "All"}] do %>
              <button
                type="button"
                phx-click="select_range"
                phx-value-range={key}
                class={[
                  "rounded-lg px-3 py-1 text-xs font-semibold transition-colors",
                  @range == key && "bg-white text-slate-900 shadow-xs dark:bg-slate-800 dark:text-white",
                  @range != key && "text-slate-500 hover:text-slate-900 dark:text-slate-400 dark:hover:text-white"
                ]}
              >
                {label}
              </button>
            <% end %>
          </div>
        </div>

        <div class="mt-6">
          <.line_chart points={@chart_points} currency={@base_currency} label="Net worth history" />
        </div>
      </div>

      <!-- Summary cards -->
      <div class="grid gap-4 sm:grid-cols-3">
        <.link
          navigate="/assets"
          class="group rounded-2xl border border-slate-200 bg-white p-5 shadow-xs transition-colors hover:border-brand-400 dark:border-slate-800 dark:bg-slate-900 dark:hover:border-brand-600"
        >
          <div class="flex items-center justify-between">
            <span class="text-xs font-semibold uppercase tracking-wider text-slate-400">Assets</span>
            <span class="text-xs font-medium text-brand-600 group-hover:underline dark:text-brand-400">View →</span>
          </div>
          <p class="mt-2 text-2xl font-bold text-slate-900 dark:text-white">
            {format_money(@summary.totalAssets, @base_currency)}
          </p>
          <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">{@summary.assetCount} item(s)</p>
        </.link>

        <.link
          navigate="/debts"
          class="group rounded-2xl border border-slate-200 bg-white p-5 shadow-xs transition-colors hover:border-brand-400 dark:border-slate-800 dark:bg-slate-900 dark:hover:border-brand-600"
        >
          <div class="flex items-center justify-between">
            <span class="text-xs font-semibold uppercase tracking-wider text-slate-400">Debts</span>
            <span class="text-xs font-medium text-brand-600 group-hover:underline dark:text-brand-400">View →</span>
          </div>
          <p class="mt-2 text-2xl font-bold text-slate-900 dark:text-white">
            {format_money(@summary.totalLiabilities, @base_currency)}
          </p>
          <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">{@summary.liabilityCount} item(s)</p>
        </.link>

        <.link
          navigate="/expenses"
          class="group rounded-2xl border border-slate-200 bg-white p-5 shadow-xs transition-colors hover:border-brand-400 dark:border-slate-800 dark:bg-slate-900 dark:hover:border-brand-600"
        >
          <div class="flex items-center justify-between">
            <span class="text-xs font-semibold uppercase tracking-wider text-slate-400">Recorded Expenses</span>
            <span class="text-xs font-medium text-brand-600 group-hover:underline dark:text-brand-400">View →</span>
          </div>
          <p class="mt-2 text-2xl font-bold text-slate-900 dark:text-white">
            {format_money(@summary.totalExpenses, @base_currency)}
          </p>
          <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">{@summary.expenseCount} expense(s)</p>
        </.link>
      </div>

      <!-- Category breakdown -->
      <%= if @summary.byCategory != [] do %>
        <% max_cat = @summary.byCategory |> Enum.map(& &1.value) |> Enum.max() |> max(1.0) %>
        <div class="rounded-2xl border border-slate-200 bg-white p-6 shadow-xs dark:border-slate-800 dark:bg-slate-900">
          <h2 class="text-base font-semibold text-slate-900 dark:text-white">Breakdown by category</h2>
          <div class="mt-4 space-y-3">
            <%= for cat <- @summary.byCategory do %>
              <% pct = min(100, round(cat.value / max_cat * 100)) %>
              <div>
                <div class="flex items-center justify-between text-sm">
                  <span class="font-medium text-slate-700 dark:text-slate-200">
                    {category_label(cat.category)}
                    <span class="ml-1 text-xs text-slate-400">({cat.count})</span>
                  </span>
                  <span class="font-semibold text-slate-900 dark:text-white">
                    {format_money(cat.value, @base_currency)}
                  </span>
                </div>
                <div class="mt-1.5 h-2 w-full overflow-hidden rounded-full bg-slate-100 dark:bg-slate-800">
                  <div
                    class={[
                      "h-full rounded-full",
                      cat.kind == "liability" && "bg-rose-500",
                      cat.kind != "liability" && "bg-brand-500"
                    ]}
                    style={"width: #{pct}%"}
                  >
                  </div>
                </div>
              </div>
            <% end %>
          </div>
        </div>
      <% else %>
        <div class="rounded-2xl border border-dashed border-slate-300 bg-white p-8 text-center dark:border-slate-700 dark:bg-slate-900">
          <p class="text-sm text-slate-600 dark:text-slate-400">
            No assets or debts recorded yet. Start by adding your first account or liability.
          </p>
          <div class="mt-4 flex justify-center gap-3">
            <.link navigate="/assets" class="rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white hover:bg-brand-700">
              Add an asset
            </.link>
            <.link navigate="/debts" class="rounded-xl border border-slate-300 px-4 py-2 text-sm font-semibold text-slate-700 hover:bg-slate-50 dark:border-slate-700 dark:text-slate-200 dark:hover:bg-slate-800">
              Add a debt
            </.link>
          </div>
        </div>
      <% end %>

      <p class="text-xs text-slate-400">
        FX source: {@summary.fx.source} (as of {format_date(@summary.fx.asOf)})
      </p>
    </div>
    """
  end
end
