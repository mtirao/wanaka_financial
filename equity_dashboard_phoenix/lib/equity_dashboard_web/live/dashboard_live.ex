defmodule EquityDashboardWeb.DashboardLive do
  use EquityDashboardWeb, :live_view

  alias EquityDashboard.{Events, InvestorProfiles, MarketData, Portfolio, Preferences}

  @impl true
  def mount(_params, _session, socket) do
    uid = socket.assigns.current_user.user_id
    if connected?(socket), do: Events.subscribe(uid)

    {:ok,
     socket
     |> assign(:page_title, "Equity Portfolio · Wanaka Equities")
     |> assign(:current_path, "/")
     |> assign(:modal, nil)
     |> assign(:trade_side, "buy")
     |> assign(:trade_ticker, "")
     |> assign(:trade_currency, socket.assigns.base_currency)
     |> assign(:trade_price, "")
     |> assign(:modal_error, nil)
     |> assign(:search_query, "")
     |> assign(:syncing_prices, false)
     |> load_dashboard()}
  end

  @impl true
  def handle_info({:eq_user_event, _}, socket) do
    {:noreply, load_dashboard(socket)}
  end

  def handle_info({:prices_synced, {:ok, %{updated: n, failed: failed}}}, socket) do
    msg =
      if failed == [] do
        "Synced live market prices for #{n} holding(s) into Wanaka Personal Financial."
      else
        "Synced #{n} holding(s); #{length(failed)} could not be refreshed right now."
      end

    {:noreply,
     socket
     |> assign(:syncing_prices, false)
     |> load_dashboard()
     |> put_flash(:info, msg)}
  end

  def handle_info({:prices_synced, {:error, {_code, msg}}}, socket) do
    {:noreply, socket |> assign(:syncing_prices, false) |> put_flash(:error, msg)}
  end

  def handle_info({:prices_synced, {:error, msg}}, socket) do
    {:noreply, socket |> assign(:syncing_prices, false) |> put_flash(:error, to_string(msg))}
  end

  @impl true
  def handle_event("jump_ticker", %{"ticker" => raw}, socket) do
    clean = raw |> String.trim() |> String.upcase()

    if clean != "" do
      {:noreply, push_navigate(socket, to: "/equities/#{URI.encode(clean)}")}
    else
      {:noreply, socket}
    end
  end

  def handle_event("sync_prices", _params, socket) do
    if socket.assigns.syncing_prices do
      {:noreply, socket}
    else
      uid = socket.assigns.current_user.user_id
      lv_pid = self()

      Task.Supervisor.start_child(EquityDashboard.TaskSupervisor, fn ->
        res = MarketData.sync_all_holdings(uid)
        send(lv_pid, {:prices_synced, res})
      end)

      {:noreply, assign(socket, :syncing_prices, true)}
    end
  end

  def handle_event("open_trade_modal", params, socket) do
    side = if params["side"] == "sell", do: "sell", else: "buy"
    ticker = String.upcase(String.trim(params["ticker"] || ""))
    currency = params["currency"] || socket.assigns.base_currency
    price = params["price"] || ""

    {:noreply,
     socket
     |> assign(:modal, :trade)
     |> assign(:trade_side, side)
     |> assign(:trade_ticker, ticker)
     |> assign(:trade_currency, currency)
     |> assign(:trade_price, price)
     |> assign(:modal_error, nil)}
  end

  def handle_event("set_trade_side", %{"side" => side}, socket) when side in ["buy", "sell"] do
    {:noreply, assign(socket, :trade_side, side)}
  end

  def handle_event("close_modal", _params, socket) do
    {:noreply, assign(socket, modal: nil, modal_error: nil)}
  end

  def handle_event("submit_trade", params, socket) do
    uid = socket.assigns.current_user.user_id
    side = params["side"] || socket.assigns.trade_side

    res =
      case side do
        "sell" -> Portfolio.record_sell(uid, params)
        _ -> Portfolio.record_buy(uid, params)
      end

    case res do
      {:ok, %{trade: trade}} ->
        verb = if trade.side == "buy", do: "Bought", else: "Sold"

        {:noreply,
         socket
         |> assign(modal: nil, modal_error: nil)
         |> load_dashboard()
         |> put_flash(:info, "#{verb} #{format_qty(trade.quantity)} #{trade.ticker} @ #{format_money(trade.price, trade.currency)} — synced to Wanaka Personal Financial.")}

      {:error, _code, msg} ->
        {:noreply, assign(socket, :modal_error, msg)}

      {:error, msg} ->
        {:noreply, assign(socket, :modal_error, msg)}
    end
  end

  defp load_dashboard(socket) do
    uid = socket.assigns.current_user.user_id
    summary = Portfolio.portfolio_summary(uid)

    socket
    |> assign(:summary, summary)
    |> assign(:base_currency, summary.base_currency)
    |> assign(:ai_engine, Preferences.resolved_ai_engine(uid))
    |> assign(:investor_standing, InvestorProfiles.ui_standing(uid))
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="space-y-6">
      <div class="flex flex-wrap items-start justify-between gap-4">
        <div>
          <h1 class="text-2xl font-bold tracking-tight text-slate-900 dark:text-white">
            Equity Portfolio Command Center
          </h1>
          <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">
            Live-synced with your Wanaka Personal Financial holdings · AI engine:
            <span class="font-medium text-slate-700 dark:text-slate-200">{@ai_engine.label}</span>
          </p>
        </div>

        <div class="flex flex-wrap items-center gap-2.5">
          <form phx-submit="jump_ticker" class="flex items-center gap-1.5">
            <input
              type="text"
              name="ticker"
              value={@search_query}
              placeholder="Analyze ticker (AAPL, SAN.MC)…"
              aria-label="Analyze any stock ticker"
              class="h-10 w-52 rounded-xl border border-slate-300/90 bg-white px-3 text-xs font-medium text-slate-900 shadow-2xs placeholder:text-slate-400 focus:border-brand-500 focus:outline-none focus:ring-2 focus:ring-brand-500/20 dark:border-slate-700 dark:bg-slate-900 dark:text-white"
            />
            <button
              type="submit"
              class="h-10 rounded-xl border border-slate-300 bg-white px-3 text-xs font-semibold text-slate-700 shadow-2xs transition hover:bg-slate-50 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-200 dark:hover:bg-slate-800 cursor-pointer"
            >
              Open
            </button>
          </form>

          <button
            :if={@summary.holding_count > 0}
            type="button"
            phx-click="sync_prices"
            disabled={@syncing_prices}
            class="inline-flex h-10 items-center gap-1.5 rounded-xl border border-slate-300 bg-white px-3.5 text-xs font-semibold text-slate-700 shadow-2xs transition hover:bg-slate-50 disabled:opacity-60 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-200 dark:hover:bg-slate-800 cursor-pointer"
          >
            <span :if={@syncing_prices} class="size-3 rounded-full border-2 border-brand-500 border-r-transparent animate-spin"></span>
            <span>{if @syncing_prices, do: "Syncing…", else: "↻ Sync live prices"}</span>
          </button>

          <button
            type="button"
            phx-click="open_trade_modal"
            phx-value-side="buy"
            class="inline-flex h-10 items-center gap-1.5 rounded-xl bg-brand-600 px-4 text-xs font-semibold text-white shadow-xs transition hover:bg-brand-700 cursor-pointer"
          >
            + Record Buy / Sell
          </button>
        </div>
      </div>

      <!-- KPI Strip -->
      <div class="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
        <div class="rounded-2xl border border-slate-200 bg-white p-5 shadow-xs dark:border-slate-800 dark:bg-slate-900">
          <p class="text-xs font-semibold uppercase tracking-wider text-slate-400">Total Equities</p>
          <p class="mt-1.5 text-2xl font-bold tabular-nums text-slate-900 dark:text-white">
            {format_money(@summary.total_equity_base, @summary.base_currency)}
          </p>
          <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">
            {@summary.holding_count} position(s) in {@summary.base_currency}
          </p>
        </div>

        <div class="rounded-2xl border border-slate-200 bg-white p-5 shadow-xs dark:border-slate-800 dark:bg-slate-900">
          <p class="text-xs font-semibold uppercase tracking-wider text-slate-400">Unrealized P&amp;L</p>
          <p class={[
            "mt-1.5 text-2xl font-bold tabular-nums",
            is_number(@summary.total_unrealized_pnl_base) and @summary.total_unrealized_pnl_base > 0 && "text-emerald-600 dark:text-emerald-400",
            is_number(@summary.total_unrealized_pnl_base) and @summary.total_unrealized_pnl_base < 0 && "text-rose-600 dark:text-rose-400",
            is_nil(@summary.total_unrealized_pnl_base) && "text-slate-900 dark:text-white"
          ]}>
            {if is_nil(@summary.total_unrealized_pnl_base), do: "—", else: format_signed_money(@summary.total_unrealized_pnl_base, @summary.base_currency)}
          </p>
          <p class="mt-1 text-xs tabular-nums text-slate-500 dark:text-slate-400">
            {if @summary.unrealized_pnl_pct, do: "#{format_pct(@summary.unrealized_pnl_pct)} vs cost basis", else: "Record trades to track cost basis"}
          </p>
        </div>

        <div class="rounded-2xl border border-slate-200 bg-white p-5 shadow-xs dark:border-slate-800 dark:bg-slate-900">
          <p class="text-xs font-semibold uppercase tracking-wider text-slate-400">Equity Allocation</p>
          <p class="mt-1.5 text-2xl font-bold tabular-nums text-slate-900 dark:text-white">
            {@summary.actual_equity_pct}%
          </p>
          <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">
            <%= if @summary.target_equity_pct do %>
              Target {@summary.target_equity_pct}% ({format_pct(@summary.allocation_gap_pct)} gap)
            <% else %>
              Complete Investor Profile for target
            <% end %>
          </p>
        </div>

        <div class="rounded-2xl border border-slate-200 bg-white p-5 shadow-xs dark:border-slate-800 dark:bg-slate-900">
          <p class="text-xs font-semibold uppercase tracking-wider text-slate-400">Risk Profile</p>
          <p class="mt-1.5 text-2xl font-bold text-slate-900 dark:text-white">
            {if @summary.investor_profile, do: tier_label(@summary.investor_profile.risk_tier), else: "Not set"}
          </p>
          <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">
            <%= if @summary.investor_profile do %>
              Score {@summary.investor_profile.risk_score}/100 · Max loss {@summary.investor_profile.max_acceptable_loss_pct}%
            <% else %>
              <.link navigate="/investor-profile?assess=1" class="font-medium text-brand-600 hover:underline dark:text-brand-400">
                Take risk assessment →
              </.link>
            <% end %>
          </p>
        </div>
      </div>

      <!-- Portfolio Equity Concentration Donut & Target Allocation -->
      <.portfolio_allocation_chart
        positions={@summary.positions}
        total_equity_base={@summary.total_equity_base}
        base_currency={@summary.base_currency}
        actual_equity_pct={@summary.actual_equity_pct}
        target_equity_pct={@summary.target_equity_pct}
        allocation_gap_pct={@summary.allocation_gap_pct}
      />

      <%= if @summary.concentrated_positions != [] do %>
        <div class="rounded-xl border border-amber-200 bg-amber-50 px-4 py-3 text-sm text-amber-900 dark:border-amber-900/60 dark:bg-amber-950/40 dark:text-amber-200">
          <strong>Concentration notice:</strong>
          {Enum.map_join(@summary.concentrated_positions, ", ", fn p -> "#{p.ticker} (#{p.weight_pct}%)" end)}
          exceeds 25% of your equity portfolio.
        </div>
      <% end %>

      <!-- Holdings Table -->
      <div class="overflow-hidden rounded-2xl border border-slate-200 bg-white shadow-xs dark:border-slate-800 dark:bg-slate-900">
        <div class="flex items-center justify-between border-b border-slate-100 px-5 py-4 dark:border-slate-800">
          <h2 class="text-base font-semibold text-slate-900 dark:text-white">
            Your Stock &amp; Equity Holdings ({@summary.holding_count})
          </h2>
          <span class="text-xs text-slate-500 dark:text-slate-400">
            Click any ticker for candlestick charts, SEC filings &amp; AI company research
          </span>
        </div>

        <%= if @summary.positions == [] do %>
          <div class="px-6 py-12 text-center">
            <p class="text-sm font-medium text-slate-700 dark:text-slate-200">No equity holdings yet</p>
            <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">
              Record your first Buy trade here or add equity holdings in Wanaka Personal Financial.
            </p>
            <button
              type="button"
              phx-click="open_trade_modal"
              phx-value-side="buy"
              class="mt-4 inline-flex items-center gap-1.5 rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white hover:bg-brand-700"
            >
              + Record first Buy
            </button>
          </div>
        <% else %>
          <div class="overflow-x-auto">
            <table class="min-w-full divide-y divide-slate-100 text-sm dark:divide-slate-800">
              <thead class="bg-slate-50/70 text-left text-xs font-semibold uppercase tracking-wide text-slate-500 dark:bg-slate-950/40 dark:text-slate-400">
                <tr>
                  <th class="px-5 py-3">Ticker</th>
                  <th class="px-4 py-3 text-right">Shares</th>
                  <th class="px-4 py-3 text-right">Latest Price</th>
                  <th class="px-4 py-3 text-right">Avg Cost</th>
                  <th class="px-4 py-3 text-right">Position Value</th>
                  <th class="px-4 py-3 text-right">Unrealized P&amp;L</th>
                  <th class="px-4 py-3 text-right">Weight</th>
                  <th class="px-4 py-3">AI Verdict</th>
                  <th class="px-5 py-3 text-right">Actions</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-slate-100 dark:divide-slate-800">
                <%= for pos <- @summary.positions do %>
                  <tr class="hover:bg-slate-50/60 dark:hover:bg-slate-800/40">
                    <td class="px-5 py-3.5">
                      <.link
                        navigate={"/equities/#{URI.encode(pos.ticker)}"}
                        class="font-semibold text-brand-700 hover:underline dark:text-brand-400"
                      >
                        {pos.ticker}
                      </.link>
                      <p class="text-xs text-slate-500 dark:text-slate-400">
                        {pos.currency} · {format_date(pos.valued_at)}
                      </p>
                    </td>
                    <td class="px-4 py-3.5 text-right tabular-nums text-slate-700 dark:text-slate-300">
                      {format_qty(pos.quantity)}
                    </td>
                    <td class="px-4 py-3.5 text-right tabular-nums font-medium text-slate-900 dark:text-white">
                      {format_money(pos.unit_price, pos.currency)}
                    </td>
                    <td class="px-4 py-3.5 text-right tabular-nums text-slate-600 dark:text-slate-400">
                      {format_money(pos.avg_cost, pos.currency)}
                    </td>
                    <td class="px-4 py-3.5 text-right tabular-nums">
                      <p class="font-semibold text-slate-900 dark:text-white">
                        {format_money(pos.position_value, pos.currency)}
                      </p>
                      <%= if pos.currency != pos.base_currency do %>
                        <p class="text-[11px] text-slate-400">
                          ≈ {format_money(pos.position_base, pos.base_currency)}
                        </p>
                      <% end %>
                    </td>
                    <td class="px-4 py-3.5 text-right tabular-nums">
                      <%= if is_number(pos.unrealized_pnl) do %>
                        <p class={[
                          "font-semibold",
                          pos.unrealized_pnl >= 0 && "text-emerald-600 dark:text-emerald-400",
                          pos.unrealized_pnl < 0 && "text-rose-600 dark:text-rose-400"
                        ]}>
                          {format_signed_money(pos.unrealized_pnl, pos.currency)}
                        </p>
                        <p class="text-[11px] text-slate-400">{format_pct(pos.unrealized_pnl_pct)}</p>
                      <% else %>
                        <span class="text-slate-400">—</span>
                      <% end %>
                    </td>
                    <td class="px-4 py-3.5 text-right tabular-nums font-medium text-slate-700 dark:text-slate-300">
                      {pos.weight_pct}%
                    </td>
                    <td class="px-4 py-3.5">
                      <%= if pos.latest_report do %>
                        <span class={["inline-flex rounded-full px-2.5 py-0.5 text-xs font-semibold", action_badge_class(pos.latest_report.action)]}>
                          {action_label(pos.latest_report.action)}
                        </span>
                      <% else %>
                        <span class="text-xs text-slate-400">Not analyzed</span>
                      <% end %>
                    </td>
                    <td class="px-5 py-3.5 text-right">
                      <div class="inline-flex items-center gap-1.5">
                        <.link
                          navigate={"/equities/#{URI.encode(pos.ticker)}"}
                          class="rounded-lg border border-sky-200 bg-sky-50 px-2.5 py-1 text-xs font-semibold text-sky-700 hover:bg-sky-100 dark:border-sky-800 dark:bg-sky-950/50 dark:text-sky-300"
                        >
                          Analyze
                        </.link>
                        <button
                          type="button"
                          phx-click="open_trade_modal"
                          phx-value-side="buy"
                          phx-value-ticker={pos.ticker}
                          phx-value-currency={pos.currency}
                          phx-value-price={pos.unit_price}
                          class="rounded-lg border border-emerald-200 bg-emerald-50 px-2.5 py-1 text-xs font-semibold text-emerald-700 hover:bg-emerald-100 dark:border-emerald-800 dark:bg-emerald-950/50 dark:text-emerald-300"
                        >
                          Buy
                        </button>
                        <button
                          type="button"
                          phx-click="open_trade_modal"
                          phx-value-side="sell"
                          phx-value-ticker={pos.ticker}
                          phx-value-currency={pos.currency}
                          phx-value-price={pos.unit_price}
                          class="rounded-lg border border-rose-200 bg-rose-50 px-2.5 py-1 text-xs font-semibold text-rose-700 hover:bg-rose-100 dark:border-rose-900 dark:bg-rose-950/50 dark:text-rose-300"
                        >
                          Sell
                        </button>
                      </div>
                    </td>
                  </tr>
                <% end %>
              </tbody>
            </table>
          </div>
        <% end %>
      </div>

      <!-- BUY / SELL MODAL -->
      <%= if @modal == :trade do %>
        <.modal_sheet
          id="record-trade-modal"
          title={if @trade_side == "buy", do: "Record Buy Trade", else: "Record Sell Trade"}
          subtitle="Updates your Wanaka Personal Financial holding & valuation automatically and logs cost basis."
          icon={:chart}
          tone={if @trade_side == "buy", do: :emerald, else: :rose}
          size={:md}
          form_submit="submit_trade"
        >
          <%= if @modal_error do %>
            <.modal_alert tone={:error} message={@modal_error} />
          <% end %>

          <input type="hidden" name="side" value={@trade_side} />

          <div class="grid grid-cols-2 gap-2">
            <button
              type="button"
              phx-click="set_trade_side"
              phx-value-side="buy"
              class={[
                "rounded-xl border px-3 py-2 text-sm font-semibold transition",
                @trade_side == "buy" && "border-emerald-500 bg-emerald-50 text-emerald-700 ring-2 ring-emerald-500/20 dark:bg-emerald-500/15 dark:text-emerald-300",
                @trade_side != "buy" && "border-slate-200 bg-white text-slate-600 dark:border-slate-800 dark:bg-slate-950 dark:text-slate-300"
              ]}
            >
              Buy shares
            </button>
            <button
              type="button"
              phx-click="set_trade_side"
              phx-value-side="sell"
              class={[
                "rounded-xl border px-3 py-2 text-sm font-semibold transition",
                @trade_side == "sell" && "border-rose-500 bg-rose-50 text-rose-700 ring-2 ring-rose-500/20 dark:bg-rose-500/15 dark:text-rose-300",
                @trade_side != "sell" && "border-slate-200 bg-white text-slate-600 dark:border-slate-800 dark:bg-slate-950 dark:text-slate-300"
              ]}
            >
              Sell shares
            </button>
          </div>

          <div class="grid gap-4 sm:grid-cols-2">
            <div>
              <div class="flex h-5 items-center justify-between">
                <label for="trade_ticker" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                  Ticker symbol
                </label>
              </div>
              <input
                id="trade_ticker"
                name="ticker"
                type="text"
                required
                value={@trade_ticker}
                placeholder="e.g. AAPL, SAN.MC"
                class={modal_input_class()}
              />
            </div>

            <div>
              <div class="flex h-5 items-center justify-between">
                <label for="trade_currency" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                  Currency
                </label>
              </div>
              <select id="trade_currency" name="currency" class={modal_select_class()}>
                <%= for curr <- supported_currencies() do %>
                  <option value={curr} selected={curr == @trade_currency}>{curr}</option>
                <% end %>
              </select>
            </div>
          </div>

          <div class="rounded-xl border border-slate-200/80 bg-slate-50/60 p-4 dark:border-slate-800 dark:bg-slate-950/40">
            <div class="grid gap-3 sm:grid-cols-3">
              <div>
                <div class="flex h-5 items-center justify-between">
                  <label for="trade_qty" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                    Shares
                  </label>
                </div>
                <input
                  id="trade_qty"
                  name="quantity"
                  type="number"
                  step="any"
                  min="0.000001"
                  required
                  placeholder="10"
                  class={modal_input_class()}
                />
              </div>
              <div>
                <div class="flex h-5 items-center justify-between">
                  <label for="trade_price" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                    Price / share
                  </label>
                </div>
                <input
                  id="trade_price"
                  name="price"
                  type="number"
                  step="any"
                  min="0"
                  required
                  value={@trade_price}
                  placeholder="0.00"
                  class={modal_input_class()}
                />
              </div>
              <div>
                <div class="flex h-5 items-center justify-between">
                  <label for="trade_fees" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                    Fees
                  </label>
                  <span class="text-[11px] text-slate-400">Opt.</span>
                </div>
                <input
                  id="trade_fees"
                  name="fees"
                  type="number"
                  step="0.01"
                  min="0"
                  value="0"
                  class={modal_input_class()}
                />
              </div>
            </div>
          </div>

          <div>
            <div class="flex h-5 items-center justify-between">
              <label for="trade_date" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                Execution date
              </label>
            </div>
            <input
              id="trade_date"
              name="executed_at"
              type="date"
              required
              value={Date.to_iso8601(Date.utc_today())}
              class={modal_input_class()}
            />
          </div>

          <div>
            <div class="flex h-5 items-center justify-between">
              <label for="trade_note" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                Investment thesis note
              </label>
              <span class="text-[11px] text-slate-400">Optional</span>
            </div>
            <textarea
              id="trade_note"
              name="thesis_note"
              rows="2"
              maxlength="500"
              placeholder="Why are you buying or selling this position?"
              class={modal_textarea_class()}
            ></textarea>
          </div>

          <:footer>
            <button type="button" phx-click="close_modal" class={modal_cancel_button_class()}>
              Cancel
            </button>
            <button type="submit" class={modal_primary_button_class()}>
              {if @trade_side == "buy", do: "Confirm Buy", else: "Confirm Sell"}
            </button>
          </:footer>
        </.modal_sheet>
      <% end %>
    </div>
    """
  end
end
