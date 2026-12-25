defmodule EquityDashboardWeb.WatchlistLive do
  use EquityDashboardWeb, :live_view

  alias EquityDashboard.{Events, Portfolio, Watchlist}

  @impl true
  def mount(_params, _session, socket) do
    uid = socket.assigns.current_user.user_id
    if connected?(socket), do: Events.subscribe(uid)

    {:ok,
     socket
     |> assign(:page_title, "Watchlist · Wanaka Equities")
     |> assign(:current_path, "/watchlist")
     |> assign(:modal, nil)
     |> assign(:modal_error, nil)
     |> assign(:buy_ticker, "")
     |> assign(:buy_currency, socket.assigns.base_currency)
     |> load_items()}
  end

  @impl true
  def handle_info({:eq_user_event, _}, socket), do: {:noreply, load_items(socket)}

  @impl true
  def handle_event("open_add", _params, socket) do
    {:noreply, assign(socket, modal: :add, modal_error: nil)}
  end

  def handle_event("open_buy", %{"ticker" => ticker, "currency" => currency}, socket) do
    {:noreply, assign(socket, modal: :buy, buy_ticker: ticker, buy_currency: currency, modal_error: nil)}
  end

  def handle_event("close_modal", _params, socket) do
    {:noreply, assign(socket, modal: nil, modal_error: nil)}
  end

  def handle_event("save_item", params, socket) do
    uid = socket.assigns.current_user.user_id

    case Watchlist.upsert_item(uid, params) do
      {:ok, item} ->
        {:noreply,
         socket
         |> assign(modal: nil, modal_error: nil)
         |> load_items()
         |> put_flash(:info, "Added #{item.ticker} to watchlist.")}

      {:error, msg} ->
        {:noreply, assign(socket, :modal_error, msg)}
    end
  end

  def handle_event("delete_item", %{"id" => id}, socket) do
    uid = socket.assigns.current_user.user_id
    Watchlist.delete_item(uid, id)
    {:noreply, socket |> load_items() |> put_flash(:info, "Removed from watchlist.")}
  end

  def handle_event("buy_from_watchlist", params, socket) do
    uid = socket.assigns.current_user.user_id

    case Portfolio.record_buy(uid, params) do
      {:ok, %{trade: t}} ->
        {:noreply,
         socket
         |> assign(modal: nil, modal_error: nil)
         |> put_flash(:info, "Bought #{format_qty(t.quantity)} #{t.ticker} — added to your Wanaka portfolio.")
         |> push_navigate(to: "/")}

      {:error, _code, msg} ->
        {:noreply, assign(socket, :modal_error, msg)}

      {:error, msg} ->
        {:noreply, assign(socket, :modal_error, msg)}
    end
  end

  defp load_items(socket) do
    assign(socket, :items, Watchlist.list_items(socket.assigns.current_user.user_id))
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="space-y-6">
      <div class="flex flex-wrap items-start justify-between gap-4">
        <div>
          <h1 class="text-2xl font-bold tracking-tight text-slate-900 dark:text-white">Equity Watchlist</h1>
          <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">
            Track candidate stocks with target buy/sell prices before committing capital.
          </p>
        </div>

        <button
          type="button"
          phx-click="open_add"
          class="rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white shadow-xs transition hover:bg-brand-700"
        >
          + Add Ticker
        </button>
      </div>

      <%= if @items == [] do %>
        <div class="rounded-2xl border border-dashed border-slate-300 bg-white p-12 text-center dark:border-slate-700 dark:bg-slate-900">
          <p class="text-sm font-semibold text-slate-900 dark:text-white">Your watchlist is empty</p>
          <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">
            Add tickers like AAPL, MSFT, NVDA, or SAN.MC to track entry targets and run AI company research.
          </p>
        </div>
      <% else %>
        <div class="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
          <%= for item <- @items do %>
            <div class="rounded-2xl border border-slate-200 bg-white p-5 shadow-xs dark:border-slate-800 dark:bg-slate-900">
              <div class="flex items-start justify-between gap-2">
                <div>
                  <.link
                    navigate={"/equities/#{URI.encode(item.ticker)}"}
                    class="text-base font-bold text-brand-700 hover:underline dark:text-brand-400"
                  >
                    {item.ticker}
                  </.link>
                  <p class="text-xs text-slate-500 dark:text-slate-400">
                    {item.company_name || "Tracked candidate"} · {item.currency}
                  </p>
                </div>
                <button
                  type="button"
                  phx-click="delete_item"
                  phx-value-id={item.id}
                  class="rounded-lg px-2 py-1 text-xs text-slate-400 hover:bg-rose-50 hover:text-rose-600 dark:hover:bg-rose-950/40"
                >
                  Remove
                </button>
              </div>

              <div class="mt-4 grid grid-cols-2 gap-2.5 text-xs">
                <div class="rounded-xl bg-slate-50 px-3 py-2 dark:bg-slate-950/60">
                  <p class="text-slate-400">Target Buy</p>
                  <p class="mt-0.5 font-semibold tabular-nums text-emerald-700 dark:text-emerald-400">
                    {format_money(item.target_buy_price, item.currency)}
                  </p>
                </div>
                <div class="rounded-xl bg-slate-50 px-3 py-2 dark:bg-slate-950/60">
                  <p class="text-slate-400">Target Sell</p>
                  <p class="mt-0.5 font-semibold tabular-nums text-rose-700 dark:text-rose-400">
                    {format_money(item.target_sell_price, item.currency)}
                  </p>
                </div>
              </div>

              <%= if item.notes do %>
                <p class="mt-3 text-xs text-slate-600 dark:text-slate-300">{item.notes}</p>
              <% end %>

              <div class="mt-4 flex items-center justify-end gap-2">
                <.link
                  navigate={"/equities/#{URI.encode(item.ticker)}"}
                  class="rounded-xl border border-sky-200 bg-sky-50 px-3 py-1.5 text-xs font-semibold text-sky-700 hover:bg-sky-100 dark:border-sky-800 dark:bg-sky-950/50 dark:text-sky-300"
                >
                  Open Workbench
                </.link>
                <button
                  type="button"
                  phx-click="open_buy"
                  phx-value-ticker={item.ticker}
                  phx-value-currency={item.currency}
                  class="rounded-xl bg-brand-600 px-3.5 py-1.5 text-xs font-semibold text-white hover:bg-brand-700 cursor-pointer"
                >
                  Buy into portfolio
                </button>
              </div>
            </div>
          <% end %>
        </div>
      <% end %>

      <%= if @modal == :add do %>
        <.modal_sheet
          id="add-watchlist-modal"
          title="Add to Watchlist"
          subtitle="Track a stock candidate and optionally set target entry and exit prices."
          icon={:bookmark}
          tone={:sky}
          size={:md}
          form_submit="save_item"
        >
          <%= if @modal_error do %>
            <.modal_alert tone={:error} message={@modal_error} />
          <% end %>

          <div class="grid gap-4 sm:grid-cols-2">
            <div>
              <div class="flex h-5 items-center justify-between">
                <label for="wl_ticker" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">Ticker</label>
              </div>
              <input id="wl_ticker" name="ticker" type="text" required placeholder="e.g. NVDA, SAN.MC" class={modal_input_class()} />
            </div>
            <div>
              <div class="flex h-5 items-center justify-between">
                <label for="wl_currency" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">Currency</label>
              </div>
              <select id="wl_currency" name="currency" class={modal_select_class()}>
                <%= for curr <- supported_currencies() do %>
                  <option value={curr} selected={curr == @base_currency}>{curr}</option>
                <% end %>
              </select>
            </div>
          </div>

          <div>
            <div class="flex h-5 items-center justify-between">
              <label for="wl_name" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">Company name</label>
              <span class="text-[11px] text-slate-400">Optional</span>
            </div>
            <input id="wl_name" name="company_name" type="text" placeholder="e.g. NVIDIA Corp." class={modal_input_class()} />
          </div>

          <div class="grid gap-4 sm:grid-cols-2">
            <div>
              <div class="flex h-5 items-center justify-between">
                <label for="wl_buy" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">Target buy</label>
                <span class="text-[11px] text-slate-400">Opt.</span>
              </div>
              <input id="wl_buy" name="target_buy_price" type="number" step="any" min="0" placeholder="0.00" class={modal_input_class()} />
            </div>
            <div>
              <div class="flex h-5 items-center justify-between">
                <label for="wl_sell" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">Target sell</label>
                <span class="text-[11px] text-slate-400">Opt.</span>
              </div>
              <input id="wl_sell" name="target_sell_price" type="number" step="any" min="0" placeholder="0.00" class={modal_input_class()} />
            </div>
          </div>

          <div>
            <div class="flex h-5 items-center justify-between">
              <label for="wl_notes" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">Notes</label>
              <span class="text-[11px] text-slate-400">Optional</span>
            </div>
            <textarea id="wl_notes" name="notes" rows="2" placeholder="Catalysts or entry thesis" class={modal_textarea_class()}></textarea>
          </div>

          <:footer>
            <button type="button" phx-click="close_modal" class={modal_cancel_button_class()}>Cancel</button>
            <button type="submit" class={modal_primary_button_class()}>Save to watchlist</button>
          </:footer>
        </.modal_sheet>
      <% end %>

      <%= if @modal == :buy do %>
        <.modal_sheet
          id="buy-watchlist-modal"
          title={"Buy #{@buy_ticker} into Portfolio"}
          subtitle="Creates or adds to your holding in Wanaka Personal Financial."
          icon={:chart}
          tone={:emerald}
          size={:sm}
          form_submit="buy_from_watchlist"
        >
          <%= if @modal_error do %>
            <.modal_alert tone={:error} message={@modal_error} />
          <% end %>

          <input type="hidden" name="ticker" value={@buy_ticker} />
          <input type="hidden" name="currency" value={@buy_currency} />

          <div class="grid gap-4 sm:grid-cols-2">
            <div>
              <div class="flex h-5 items-center justify-between">
                <label for="wl_buy_qty" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">Shares</label>
              </div>
              <input id="wl_buy_qty" name="quantity" type="number" step="any" min="0.000001" required placeholder="5" class={modal_input_class()} />
            </div>
            <div>
              <div class="flex h-5 items-center justify-between">
                <label for="wl_buy_price" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">Price ({@buy_currency})</label>
              </div>
              <input id="wl_buy_price" name="price" type="number" step="any" min="0" required placeholder="0.00" class={modal_input_class()} />
            </div>
          </div>

          <div>
            <div class="flex h-5 items-center justify-between">
              <label for="wl_buy_date" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">Date</label>
            </div>
            <input id="wl_buy_date" name="executed_at" type="date" required value={Date.to_iso8601(Date.utc_today())} class={modal_input_class()} />
          </div>

          <:footer>
            <button type="button" phx-click="close_modal" class={modal_cancel_button_class()}>Cancel</button>
            <button type="submit" class={modal_primary_button_class()}>Confirm Buy</button>
          </:footer>
        </.modal_sheet>
      <% end %>
    </div>
    """
  end
end
