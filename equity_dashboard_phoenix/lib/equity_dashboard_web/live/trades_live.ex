defmodule EquityDashboardWeb.TradesLive do
  use EquityDashboardWeb, :live_view

  alias EquityDashboard.{Events, Portfolio}

  @impl true
  def mount(_params, _session, socket) do
    uid = socket.assigns.current_user.user_id
    if connected?(socket), do: Events.subscribe(uid)

    {:ok,
     socket
     |> assign(:page_title, "Trade Journal · Wanaka Equities")
     |> assign(:current_path, "/trades")
     |> assign(:side_filter, "all")
     |> load_trades()}
  end

  @impl true
  def handle_info({:eq_user_event, _}, socket), do: {:noreply, load_trades(socket)}

  @impl true
  def handle_event("filter_side", %{"side" => side}, socket) when side in ~w(all buy sell) do
    {:noreply, socket |> assign(:side_filter, side) |> load_trades()}
  end

  defp load_trades(socket) do
    opts = if socket.assigns.side_filter == "all", do: [], else: [side: socket.assigns.side_filter]
    assign(socket, :trades, Portfolio.list_trades(socket.assigns.current_user.user_id, opts))
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="space-y-6">
      <div class="flex flex-wrap items-center justify-between gap-4">
        <div>
          <h1 class="text-2xl font-bold tracking-tight text-slate-900 dark:text-white">Trade Journal</h1>
          <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">
            Every Buy and Sell recorded here syncs directly with Wanaka Personal Financial holdings and cost basis.
          </p>
        </div>

        <div class="inline-flex rounded-xl border border-slate-200 bg-white p-1 dark:border-slate-800 dark:bg-slate-900">
          <%= for {val, label} <- [{"all", "All"}, {"buy", "Buys"}, {"sell", "Sells"}] do %>
            <button
              type="button"
              phx-click="filter_side"
              phx-value-side={val}
              class={[
                "rounded-lg px-3 py-1.5 text-xs font-semibold transition",
                @side_filter == val && "bg-brand-600 text-white",
                @side_filter != val && "text-slate-600 hover:text-slate-900 dark:text-slate-300"
              ]}
            >
              {label}
            </button>
          <% end %>
        </div>
      </div>

      <div class="overflow-hidden rounded-2xl border border-slate-200 bg-white shadow-xs dark:border-slate-800 dark:bg-slate-900">
        <%= if @trades == [] do %>
          <div class="px-6 py-12 text-center text-sm text-slate-500 dark:text-slate-400">
            No trades recorded yet.
          </div>
        <% else %>
          <div class="overflow-x-auto">
            <table class="min-w-full divide-y divide-slate-100 text-sm dark:divide-slate-800">
              <thead class="bg-slate-50/70 text-left text-xs font-semibold uppercase tracking-wide text-slate-500 dark:bg-slate-950/40 dark:text-slate-400">
                <tr>
                  <th class="px-5 py-3">Date</th>
                  <th class="px-4 py-3">Side</th>
                  <th class="px-4 py-3">Ticker</th>
                  <th class="px-4 py-3 text-right">Shares</th>
                  <th class="px-4 py-3 text-right">Price</th>
                  <th class="px-4 py-3 text-right">Total</th>
                  <th class="px-5 py-3">Thesis Note</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-slate-100 dark:divide-slate-800">
                <%= for t <- @trades do %>
                  <% gross = Decimal.to_float(t.quantity) * Decimal.to_float(t.price) %>
                  <tr>
                    <td class="px-5 py-3.5 text-slate-600 dark:text-slate-300">{format_date(t.executed_at)}</td>
                    <td class="px-4 py-3.5">
                      <span class={[
                        "inline-flex rounded-full px-2.5 py-0.5 text-xs font-semibold",
                        t.side == "buy" && "bg-emerald-50 text-emerald-700 dark:bg-emerald-500/15 dark:text-emerald-300",
                        t.side == "sell" && "bg-rose-50 text-rose-700 dark:bg-rose-500/15 dark:text-rose-300"
                      ]}>
                        {String.upcase(t.side)}
                      </span>
                    </td>
                    <td class="px-4 py-3.5 font-semibold">
                      <.link navigate={"/equities/#{URI.encode(t.ticker)}"} class="text-brand-700 hover:underline dark:text-brand-400">
                        {t.ticker}
                      </.link>
                    </td>
                    <td class="px-4 py-3.5 text-right tabular-nums text-slate-700 dark:text-slate-300">{format_qty(t.quantity)}</td>
                    <td class="px-4 py-3.5 text-right tabular-nums text-slate-700 dark:text-slate-300">{format_money(t.price, t.currency)}</td>
                    <td class="px-4 py-3.5 text-right tabular-nums font-semibold text-slate-900 dark:text-white">{format_money(gross, t.currency)}</td>
                    <td class="px-5 py-3.5 text-xs text-slate-500 dark:text-slate-400">{t.thesis_note || "—"}</td>
                  </tr>
                <% end %>
              </tbody>
            </table>
          </div>
        <% end %>
      </div>
    </div>
    """
  end
end
