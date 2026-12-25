defmodule EquityDashboardWeb.EquityWorkbenchLive do
  @moduledoc """
  Deep Equity & Company Analysis Workbench (`/equities/:ticker`).
  Integrates:
  - Interactive TradingView Lightweight Charts v5 candlestick + volume + SMA/Bollinger/RSI/MACD
    with user's average cost basis line & Buy/Sell trade markers
  - Live-streaming multi-tool Agentic AI Company & Equity Research Memo (Anthropic / Gemini / Antigravity)
  - Company Fundamentals, Valuation Multiples & SEC EDGAR 10-K/10-Q/XBRL Financials
  - Company News & Sentiment (Yahoo Finance + Google News RSS)
  - User Position, Trade History & Record Buy/Sell modal syncing to shared Wanaka tables
  """

  use EquityDashboardWeb, :live_view

  alias EquityDashboard.{Events, InvestorProfiles, MarketData, Portfolio, Preferences, Research, Watchlist}
  alias EquityDashboard.Agent.{Memo, Runner}
  alias EquityDashboardWeb.ChartComponents

  @default_overlays %{sma: true, bollinger: false, position: true, levels: false, rsi: true, macd: true}

  @impl true
  def mount(%{"ticker" => raw_ticker}, _session, socket) do
    ticker = raw_ticker |> URI.decode() |> String.trim() |> String.upcase()
    uid = socket.assigns.current_user.user_id

    if connected?(socket), do: Events.subscribe(uid)

    socket =
      socket
      |> assign(:ticker, ticker)
      |> assign(:page_title, "#{ticker} · Equity Workbench · Wanaka Equities")
      |> assign(:current_path, "/equities/#{ticker}")
      |> assign(:active_tab, "ai")
      |> assign(:timeframe, "1y")
      |> assign(:overlays, @default_overlays)
      |> assign(:chart_loading, false)
      |> assign(:chart_error, nil)
      |> assign(:chart_data, nil)
      |> assign(:technicals, nil)
      |> assign(:chart_payload, nil)
      |> assign(:fundamentals_loading, false)
      |> assign(:fundamentals, nil)
      |> assign(:fundamentals_error, nil)
      |> assign(:sec_loading, false)
      |> assign(:sec_data, nil)
      |> assign(:news_loading, false)
      |> assign(:news_items, [])
      |> assign(:research_running, false)
      |> assign(:research_steps, [])
      |> assign(:research_error, nil)
      |> assign(:research_question, "")
      |> assign(:selected_report_id, nil)
      |> assign(:modal, nil)
      |> assign(:modal_error, nil)
      |> assign(:trade_side, "buy")
      |> assign(:trade_qty, "")
      |> assign(:trade_price, "")
      |> assign(:trade_fees, "0")
      |> assign(:trade_currency, socket.assigns.base_currency)
      |> assign(:trade_date, Date.utc_today() |> Date.to_iso8601())
      |> load_user_data()

    auto_fetch? =
      Application.get_env(:equity_dashboard, :market_data, [])
      |> Keyword.get(:auto_fetch_on_mount, true)

    socket =
      if connected?(socket) and auto_fetch? do
        socket
        |> start_chart_fetch("1y")
        |> start_company_data_fetches()
      else
        socket
      end

    {:ok, socket}
  end

  # ------------------------------------------------------------------ Async & PubSub Messages

  @impl true
  def handle_info({:eq_user_event, _}, socket) do
    {:noreply, load_user_data(socket)}
  end

  def handle_info({:chart_loaded, tf, {:ok, %{chart: chart, technicals: tech}}}, socket) do
    if tf == socket.assigns.timeframe do
      payload =
        ChartComponents.build_candle_payload(chart, tech,
          avg_cost: socket.assigns.position && socket.assigns.position.avg_cost,
          trades: socket.assigns.trades
        )

      {:noreply,
       socket
       |> assign(:chart_loading, false)
       |> assign(:chart_error, nil)
       |> assign(:chart_data, chart)
       |> assign(:technicals, tech)
       |> assign(:chart_payload, payload)
       |> push_event("chart:update", payload)}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:chart_loaded, tf, {:error, {_kind, msg}}}, socket) do
    if tf == socket.assigns.timeframe do
      {:noreply, assign(socket, chart_loading: false, chart_error: msg)}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:chart_loaded, tf, {:error, _}}, socket) do
    if tf == socket.assigns.timeframe do
      {:noreply, assign(socket, chart_loading: false, chart_error: "Unable to load chart data right now.")}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:fundamentals_loaded, {:ok, data}}, socket) do
    # Re-fetch news with company name if news hasn't loaded rich international coverage yet
    {:noreply, assign(socket, fundamentals_loading: false, fundamentals: data, fundamentals_error: nil)}
  end

  def handle_info({:fundamentals_loaded, {:error, {_kind, msg}}}, socket) do
    {:noreply, assign(socket, fundamentals_loading: false, fundamentals_error: msg)}
  end

  def handle_info({:fundamentals_loaded, _}, socket) do
    {:noreply, assign(socket, fundamentals_loading: false)}
  end

  def handle_info({:sec_loaded, {:ok, data}}, socket) do
    {:noreply, assign(socket, sec_loading: false, sec_data: data)}
  end

  def handle_info({:sec_loaded, _}, socket) do
    {:noreply, assign(socket, sec_loading: false)}
  end

  def handle_info({:news_loaded, {:ok, items}}, socket) do
    {:noreply, assign(socket, news_loading: false, news_items: items)}
  end

  def handle_info({:news_loaded, _}, socket) do
    {:noreply, assign(socket, news_loading: false)}
  end

  def handle_info({:agent_step, step}, socket) do
    {:noreply, assign(socket, :research_steps, socket.assigns.research_steps ++ [step])}
  end

  def handle_info({:research_completed, {:ok, %{report: report}}}, socket) do
    socket =
      socket
      |> assign(:research_running, false)
      |> assign(:research_error, nil)
      |> assign(:selected_report_id, report && report.id)
      |> load_user_data()
      |> put_flash(:info, "AI research memo completed and saved for #{socket.assigns.ticker}.")

    {:noreply, socket}
  end

  def handle_info({:research_completed, {:error, msg}}, socket) do
    {:noreply,
     socket
     |> assign(:research_running, false)
     |> assign(:research_error, msg)}
  end

  # ------------------------------------------------------------------ UI Events

  @impl true
  def handle_event("set_tab", %{"tab" => tab}, socket) when tab in ~w(ai fundamentals news position) do
    {:noreply, assign(socket, :active_tab, tab)}
  end

  def handle_event("set_timeframe", %{"timeframe" => tf}, socket) do
    if tf in MarketData.valid_timeframes() do
      {:noreply, start_chart_fetch(socket, tf)}
    else
      {:noreply, socket}
    end
  end

  def handle_event("toggle_overlay", %{"overlay" => key}, socket) do
    atom_key =
      case key do
        "sma" -> :sma
        "bollinger" -> :bollinger
        "position" -> :position
        "levels" -> :levels
        "rsi" -> :rsi
        "macd" -> :macd
        _ -> nil
      end

    if atom_key do
      next = Map.update!(socket.assigns.overlays, atom_key, &(!&1))

      {:noreply,
       socket
       |> assign(:overlays, next)
       |> push_event("chart:overlays", next)}
    else
      {:noreply, socket}
    end
  end

  def handle_event("run_research", params, socket) do
    if socket.assigns.research_running do
      {:noreply, socket}
    else
      question = String.trim(params["question"] || socket.assigns.research_question || "")
      uid = socket.assigns.current_user.user_id
      ticker = socket.assigns.ticker
      lv_pid = self()

      Task.Supervisor.start_child(EquityDashboard.TaskSupervisor, fn ->
        res = Runner.research(uid, ticker, question: question, notify_pid: lv_pid)
        send(lv_pid, {:research_completed, res})
      end)

      {:noreply,
       socket
       |> assign(:active_tab, "ai")
       |> assign(:research_running, true)
       |> assign(:research_error, nil)
       |> assign(:research_question, question)
       |> assign(:research_steps, [
         %{type: :thinking, tool: nil, label: "Initializing #{socket.assigns.ai_engine.label} research agent…", at: DateTime.utc_now()}
       ])}
    end
  end

  def handle_event("select_report", %{"id" => id}, socket) do
    {:noreply, assign(socket, :selected_report_id, id)}
  end

  def handle_event("toggle_watchlist", _params, socket) do
    uid = socket.assigns.current_user.user_id
    ticker = socket.assigns.ticker

    if socket.assigns.watchlist_item do
      Watchlist.delete_item(uid, socket.assigns.watchlist_item.id)

      {:noreply,
       socket
       |> load_user_data()
       |> put_flash(:info, "Removed #{ticker} from watchlist.")}
    else
      company_name = resolve_company_name(socket.assigns)
      currency = resolve_currency(socket.assigns)

      case Watchlist.upsert_item(uid, %{
             "ticker" => ticker,
             "company_name" => company_name,
             "currency" => currency
           }) do
        {:ok, _} ->
          {:noreply,
           socket
           |> load_user_data()
           |> put_flash(:info, "Added #{ticker} to watchlist.")}

        {:error, msg} ->
          {:noreply, put_flash(socket, :error, msg)}
      end
    end
  end

  def handle_event("open_trade_modal", params, socket) do
    side = if params["side"] == "sell", do: "sell", else: "buy"
    live_price = resolve_live_price(socket.assigns)
    price_str = if is_number(live_price), do: :erlang.float_to_binary(live_price * 1.0, decimals: 2), else: ""

    {:noreply,
     socket
     |> assign(:modal, :trade)
     |> assign(:modal_error, nil)
     |> assign(:trade_side, side)
     |> assign(:trade_qty, "")
     |> assign(:trade_price, price_str)
     |> assign(:trade_fees, "0")
     |> assign(:trade_currency, resolve_currency(socket.assigns))
     |> assign(:trade_date, Date.utc_today() |> Date.to_iso8601())}
  end

  def handle_event("set_trade_side", %{"side" => side}, socket) when side in ["buy", "sell"] do
    {:noreply, assign(socket, :trade_side, side)}
  end

  def handle_event("trade_form_change", params, socket) do
    {:noreply,
     socket
     |> assign(:trade_qty, params["quantity"] || socket.assigns.trade_qty)
     |> assign(:trade_price, params["price"] || socket.assigns.trade_price)
     |> assign(:trade_fees, params["fees"] || socket.assigns.trade_fees)
     |> assign(:trade_currency, params["currency"] || socket.assigns.trade_currency)
     |> assign(:trade_date, params["executed_at"] || socket.assigns.trade_date)}
  end

  def handle_event("use_live_price", _params, socket) do
    case resolve_live_price(socket.assigns) do
      p when is_number(p) and p > 0 ->
        {:noreply, assign(socket, :trade_price, :erlang.float_to_binary(p * 1.0, decimals: 2))}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("close_modal", _params, socket) do
    {:noreply, assign(socket, modal: nil, modal_error: nil)}
  end

  def handle_event("submit_trade", params, socket) do
    uid = socket.assigns.current_user.user_id
    side = params["side"] || socket.assigns.trade_side
    active_report = active_report(socket.assigns)

    enriched =
      params
      |> Map.put("ticker", socket.assigns.ticker)
      |> then(fn p ->
        if active_report, do: Map.put(p, "report_id", active_report.id), else: p
      end)

    res =
      case side do
        "sell" -> Portfolio.record_sell(uid, enriched)
        _ -> Portfolio.record_buy(uid, enriched)
      end

    case res do
      {:ok, %{trade: trade}} ->
        verb = if trade.side == "buy", do: "Bought", else: "Sold"

        socket =
          socket
          |> assign(modal: nil, modal_error: nil)
          |> load_user_data()
          |> refresh_chart_markers()
          |> put_flash(
            :info,
            "#{verb} #{format_qty(trade.quantity)} #{trade.ticker} @ #{format_money(trade.price, trade.currency)} — synced to Wanaka Personal Financial."
          )

        {:noreply, socket}

      {:error, _code, msg} ->
        {:noreply, assign(socket, :modal_error, msg)}

      {:error, msg} ->
        {:noreply, assign(socket, :modal_error, msg)}
    end
  end

  # ------------------------------------------------------------------ Helpers

  defp load_user_data(socket) do
    uid = socket.assigns.current_user.user_id
    ticker = socket.assigns.ticker
    summary = Portfolio.portfolio_summary(uid)
    position = Enum.find(summary.positions, &(&1.ticker == ticker))
    trades = Portfolio.list_trades(uid, ticker: ticker, limit: 30)
    reports = Research.list_reports_for_ticker(uid, ticker, 10)
    watchlist_item = Watchlist.get_by_ticker(uid, ticker)

    selected_id =
      cond do
        socket.assigns[:selected_report_id] && Enum.any?(reports, &(&1.id == socket.assigns.selected_report_id)) ->
          socket.assigns.selected_report_id

        reports != [] ->
          hd(reports).id

        true ->
          nil
      end

    socket
    |> assign(:summary, summary)
    |> assign(:position, position)
    |> assign(:trades, trades)
    |> assign(:reports, reports)
    |> assign(:selected_report_id, selected_id)
    |> assign(:watchlist_item, watchlist_item)
    |> assign(:ai_engine, Preferences.resolved_ai_engine(uid))
    |> assign(:investor_standing, InvestorProfiles.ui_standing(uid))
  end

  defp refresh_chart_markers(socket) do
    if socket.assigns.chart_data && socket.assigns.technicals do
      payload =
        ChartComponents.build_candle_payload(socket.assigns.chart_data, socket.assigns.technicals,
          avg_cost: socket.assigns.position && socket.assigns.position.avg_cost,
          trades: socket.assigns.trades
        )

      socket
      |> assign(:chart_payload, payload)
      |> push_event("chart:update", payload)
    else
      socket
    end
  end

  defp start_chart_fetch(socket, timeframe) do
    ticker = socket.assigns.ticker
    lv_pid = self()

    Task.Supervisor.start_child(EquityDashboard.TaskSupervisor, fn ->
      res = MarketData.get_technical_analysis(ticker, timeframe)
      send(lv_pid, {:chart_loaded, timeframe, res})
    end)

    assign(socket, timeframe: timeframe, chart_loading: true, chart_error: nil)
  end

  defp start_company_data_fetches(socket) do
    ticker = socket.assigns.ticker
    lv_pid = self()

    Task.Supervisor.start_child(EquityDashboard.TaskSupervisor, fn ->
      res = MarketData.get_fundamentals(ticker)
      send(lv_pid, {:fundamentals_loaded, res})

      company_name =
        case res do
          {:ok, %{profile: %{company_name: n}}} when is_binary(n) -> n
          _ -> nil
        end

      news_res = MarketData.get_company_news(ticker, company_name)
      send(lv_pid, {:news_loaded, news_res})
    end)

    Task.Supervisor.start_child(EquityDashboard.TaskSupervisor, fn ->
      res = MarketData.get_sec_filings(ticker)
      send(lv_pid, {:sec_loaded, res})
    end)

    assign(socket, fundamentals_loading: true, sec_loading: true, news_loading: true)
  end

  defp active_report(assigns) do
    Enum.find(assigns.reports, &(&1.id == assigns.selected_report_id)) || List.first(assigns.reports)
  end

  defp resolve_company_name(assigns) do
    (assigns.fundamentals && get_in(assigns.fundamentals, [:profile, :company_name])) ||
      (assigns.chart_data && assigns.chart_data.company_name) ||
      (assigns.watchlist_item && assigns.watchlist_item.company_name) ||
      (active_report(assigns) && active_report(assigns).company_name) ||
      assigns.ticker
  end

  defp resolve_currency(assigns) do
    (assigns.chart_data && assigns.chart_data.currency) ||
      (assigns.fundamentals && assigns.fundamentals.currency) ||
      (assigns.position && assigns.position.currency) ||
      (assigns.watchlist_item && assigns.watchlist_item.currency) ||
      assigns.base_currency
  end

  defp resolve_live_price(assigns) do
    (assigns.chart_data && assigns.chart_data.regular_market_price) ||
      (assigns.fundamentals && get_in(assigns.fundamentals, [:financials, :current_price])) ||
      (assigns.position && assigns.position.unit_price)
  end

  defp compute_trade_preview(assigns) do
    qty = parse_pos_float(assigns.trade_qty)
    price = parse_pos_float(assigns.trade_price)
    fees = parse_pos_float(assigns.trade_fees) || 0.0

    if is_number(qty) and is_number(price) and qty > 0 and price >= 0 do
      gross = Float.round(qty * price, 2)
      net = if assigns.trade_side == "buy", do: Float.round(gross + fees, 2), else: Float.round(max(0.0, gross - fees), 2)
      cur_shares = (assigns.position && assigns.position.quantity) || 0.0
      new_shares = if assigns.trade_side == "buy", do: Float.round(cur_shares + qty, 4), else: Float.round(max(0.0, cur_shares - qty), 4)
      %{gross: gross, net: net, new_shares: new_shares}
    else
      nil
    end
  end

  defp parse_pos_float(val) when is_binary(val) do
    case Float.parse(String.trim(val)) do
      {n, _} when n >= 0 -> n
      _ -> nil
    end
  end

  defp parse_pos_float(_), do: nil

  defp format_compact_money(nil, _curr), do: "—"

  defp format_compact_money(n, curr) when is_number(n) do
    abs_n = abs(n * 1.0)
    sign = if n < 0, do: "-", else: ""
    prefix = if curr == "EUR", do: "€", else: if(curr == "GBP", do: "£", else: "$")

    cond do
      abs_n >= 1.0e12 -> "#{sign}#{prefix}#{:erlang.float_to_binary(abs_n / 1.0e12, decimals: 2)}T"
      abs_n >= 1.0e9 -> "#{sign}#{prefix}#{:erlang.float_to_binary(abs_n / 1.0e9, decimals: 2)}B"
      abs_n >= 1.0e6 -> "#{sign}#{prefix}#{:erlang.float_to_binary(abs_n / 1.0e6, decimals: 2)}M"
      true -> format_money(n, curr)
    end
  end

  defp format_ratio(nil), do: "—"
  defp format_ratio(n) when is_number(n), do: "#{:erlang.float_to_binary(n * 1.0, decimals: 2)}×"

  defp format_plain_pct(nil), do: "—"
  defp format_plain_pct(n) when is_number(n), do: "#{:erlang.float_to_binary(n * 1.0, decimals: 1)}%"

  defp tech_badge_class("STRONG_BUY"), do: "bg-emerald-600 text-white"
  defp tech_badge_class("BUY"), do: "bg-emerald-50 text-emerald-700 ring-1 ring-inset ring-emerald-200 dark:bg-emerald-500/15 dark:text-emerald-300 dark:ring-emerald-500/30"
  defp tech_badge_class("SELL"), do: "bg-rose-50 text-rose-700 ring-1 ring-inset ring-rose-200 dark:bg-rose-500/15 dark:text-rose-300 dark:ring-rose-500/30"
  defp tech_badge_class("STRONG_SELL"), do: "bg-rose-600 text-white"
  defp tech_badge_class(_), do: "bg-slate-100 text-slate-700 ring-1 ring-inset ring-slate-200 dark:bg-slate-800 dark:text-slate-300 dark:ring-slate-700"

  # ------------------------------------------------------------------ Render

  @impl true
  def render(assigns) do
    report = active_report(assigns)
    memo = if report, do: report.report_json || %{}, else: nil
    live_price = resolve_live_price(assigns)
    currency = resolve_currency(assigns)
    company_name = resolve_company_name(assigns)
    trade_preview = if assigns.modal == :trade, do: compute_trade_preview(assigns), else: nil

    assigns =
      assigns
      |> assign(:active_report, report)
      |> assign(:active_memo, memo)
      |> assign(:live_price, live_price)
      |> assign(:currency, currency)
      |> assign(:company_name, company_name)
      |> assign(:trade_preview, trade_preview)

    ~H"""
    <div class="space-y-6">
      <!-- Breadcrumb & Header Strip -->
      <div class="rounded-2xl border border-slate-200 bg-white p-5 shadow-xs dark:border-slate-800 dark:bg-slate-900">
        <div class="flex flex-wrap items-start justify-between gap-4">
          <div class="min-w-0">
            <div class="flex items-center gap-2 text-xs text-slate-500 dark:text-slate-400">
              <.link navigate="/" class="hover:text-brand-600 dark:hover:text-brand-400">← Portfolio</.link>
              <span>·</span>
              <span class="font-semibold text-slate-700 dark:text-slate-200">{@ticker}</span>
              <span :if={@chart_data && @chart_data.exchange}>· {@chart_data.exchange}</span>
            </div>

            <div class="mt-1.5 flex flex-wrap items-baseline gap-3">
              <h1 class="text-2xl font-bold tracking-tight text-slate-900 dark:text-white">
                {@company_name}
              </h1>
              <span class="rounded-lg bg-slate-100 px-2 py-0.5 text-xs font-bold tracking-wide text-slate-700 dark:bg-slate-800 dark:text-slate-200">
                {@ticker}
              </span>
              <span :if={@fundamentals && @fundamentals.profile.sector} class="rounded-full bg-sky-50 px-2.5 py-0.5 text-xs font-medium text-sky-700 dark:bg-sky-950/50 dark:text-sky-300">
                {@fundamentals.profile.sector}
              </span>
              <span :if={@fundamentals && @fundamentals.profile.industry} class="hidden sm:inline-flex rounded-full bg-slate-100 px-2.5 py-0.5 text-xs text-slate-600 dark:bg-slate-800 dark:text-slate-300">
                {@fundamentals.profile.industry}
              </span>
            </div>

            <!-- Live Price + Day Change + Position Pill -->
            <div class="mt-3 flex flex-wrap items-center gap-4">
              <div class="flex items-baseline gap-2.5 tabular-nums">
                <span class="text-3xl font-bold tracking-tight text-slate-900 dark:text-white">
                  {format_money(@live_price, @currency)}
                </span>
                <%= if @chart_data && is_number(@chart_data.day_change) do %>
                  <span class={[
                    "rounded-full px-2.5 py-0.5 text-xs font-semibold",
                    @chart_data.day_change >= 0 && "bg-emerald-50 text-emerald-700 dark:bg-emerald-950/50 dark:text-emerald-300",
                    @chart_data.day_change < 0 && "bg-rose-50 text-rose-700 dark:bg-rose-950/50 dark:text-rose-300"
                  ]}>
                    {format_signed_money(@chart_data.day_change, @currency)} ({format_pct(@chart_data.day_change_pct)})
                  </span>
                <% end %>
              </div>

              <%= if @position do %>
                <div class="inline-flex flex-wrap items-center gap-2 rounded-xl border border-emerald-200/80 bg-emerald-50/70 px-3 py-1.5 text-xs dark:border-emerald-800/70 dark:bg-emerald-950/30 tabular-nums">
                  <span class="font-semibold text-emerald-800 dark:text-emerald-300">
                    Owned: {format_qty(@position.quantity)} sh
                  </span>
                  <span class="text-slate-400">·</span>
                  <span class="text-slate-600 dark:text-slate-300">
                    Avg {format_money(@position.avg_cost, @position.currency)}
                  </span>
                  <span class="text-slate-400">·</span>
                  <span class="font-semibold text-slate-900 dark:text-white">
                    {@position.weight_pct}% of equities
                  </span>
                </div>
              <% else %>
                <span class="inline-flex items-center rounded-xl border border-dashed border-slate-300 px-3 py-1 text-xs text-slate-500 dark:border-slate-700 dark:text-slate-400">
                  Not in portfolio
                </span>
              <% end %>
            </div>
          </div>

          <!-- Primary Action Buttons -->
          <div class="flex flex-wrap items-center gap-2">
            <button
              type="button"
              phx-click="toggle_watchlist"
              class={[
                "rounded-xl border px-3.5 py-2 text-xs font-semibold transition cursor-pointer",
                if(@watchlist_item,
                  do: "border-sky-200 bg-sky-50 text-sky-700 hover:bg-sky-100 dark:border-sky-800 dark:bg-sky-950/40 dark:text-sky-300",
                  else: "border-slate-300 bg-white text-slate-700 hover:bg-slate-50 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-200 dark:hover:bg-slate-800"
                )
              ]}
            >
              {if @watchlist_item, do: "★ On Watchlist", else: "☆ Watchlist"}
            </button>

            <button
              type="button"
              phx-click="run_research"
              disabled={@research_running}
              class="inline-flex items-center gap-1.5 rounded-xl bg-gradient-to-r from-brand-600 to-sky-600 px-4 py-2 text-xs font-semibold text-white shadow-xs transition hover:opacity-95 disabled:opacity-60 cursor-pointer"
            >
              <span :if={@research_running} class="size-3 rounded-full border-2 border-white border-r-transparent animate-spin"></span>
              <span>{if @research_running, do: "Researching…", else: "✦ Run AI Research"}</span>
            </button>

            <button
              type="button"
              phx-click="open_trade_modal"
              phx-value-side="buy"
              class="rounded-xl bg-brand-600 px-4 py-2 text-xs font-semibold text-white shadow-xs transition hover:bg-brand-700 cursor-pointer"
            >
              Buy / Sell
            </button>
          </div>
        </div>
      </div>

      <!-- Interactive TradingView Candlestick Chart -->
      <.equity_candle_chart
        id={"workbench-chart-#{@ticker}"}
        payload={@chart_payload}
        timeframe={@timeframe}
        overlays={@overlays}
        loading={@chart_loading}
        error={@chart_error}
      />

      <!-- Rule-Based Technical Snapshot Strip -->
      <div :if={@technicals} class="grid gap-3 sm:grid-cols-2 lg:grid-cols-6">
        <div class="rounded-xl border border-slate-200 bg-white px-4 py-3 dark:border-slate-800 dark:bg-slate-900">
          <p class="text-[11px] font-semibold uppercase tracking-wide text-slate-400">Tech Signal</p>
          <div class="mt-1 flex items-center gap-2">
            <span class={["inline-flex rounded-full px-2 py-0.5 text-xs font-bold", tech_badge_class(@technicals.signal)]}>
              {String.replace(@technicals.signal, "_", " ")}
            </span>
            <span class="text-xs font-semibold tabular-nums text-slate-600 dark:text-slate-300">
              {if @technicals.score > 0, do: "+#{@technicals.score}", else: "#{@technicals.score}"}/7
            </span>
          </div>
        </div>
        <div class="rounded-xl border border-slate-200 bg-white px-4 py-3 dark:border-slate-800 dark:bg-slate-900">
          <p class="text-[11px] font-semibold uppercase tracking-wide text-slate-400">RSI (14)</p>
          <p class="mt-1 text-base font-bold tabular-nums text-slate-900 dark:text-white">
            {@technicals.latest.rsi14 || "—"}
          </p>
        </div>
        <div class="rounded-xl border border-slate-200 bg-white px-4 py-3 dark:border-slate-800 dark:bg-slate-900">
          <p class="text-[11px] font-semibold uppercase tracking-wide text-slate-400">SMA 50 / 200</p>
          <p class="mt-1 text-sm font-semibold tabular-nums text-slate-900 dark:text-white">
            {format_money(@technicals.latest.sma50, @currency)} / {format_money(@technicals.latest.sma200, @currency)}
          </p>
        </div>
        <div class="rounded-xl border border-slate-200 bg-white px-4 py-3 dark:border-slate-800 dark:bg-slate-900">
          <p class="text-[11px] font-semibold uppercase tracking-wide text-slate-400">MACD Hist</p>
          <p class={[
            "mt-1 text-base font-bold tabular-nums",
            is_number(@technicals.latest.macd_histogram) && @technicals.latest.macd_histogram >= 0 && "text-emerald-600 dark:text-emerald-400",
            is_number(@technicals.latest.macd_histogram) && @technicals.latest.macd_histogram < 0 && "text-rose-600 dark:text-rose-400"
          ]}>
            {@technicals.latest.macd_histogram || "—"}
          </p>
        </div>
        <div class="rounded-xl border border-slate-200 bg-white px-4 py-3 dark:border-slate-800 dark:bg-slate-900">
          <p class="text-[11px] font-semibold uppercase tracking-wide text-slate-400">Support</p>
          <p class="mt-1 text-xs font-semibold tabular-nums text-emerald-700 dark:text-emerald-400">
            {if @technicals.support_levels != [], do: Enum.map_join(@technicals.support_levels, " · ", &format_money(&1, @currency)), else: "—"}
          </p>
        </div>
        <div class="rounded-xl border border-slate-200 bg-white px-4 py-3 dark:border-slate-800 dark:bg-slate-900">
          <p class="text-[11px] font-semibold uppercase tracking-wide text-slate-400">Resistance</p>
          <p class="mt-1 text-xs font-semibold tabular-nums text-rose-700 dark:text-rose-400">
            {if @technicals.resistance_levels != [], do: Enum.map_join(@technicals.resistance_levels, " · ", &format_money(&1, @currency)), else: "—"}
          </p>
        </div>
      </div>

      <!-- Tabbed Intelligence Workspace -->
      <div class="rounded-2xl border border-slate-200 bg-white shadow-xs dark:border-slate-800 dark:bg-slate-900 overflow-hidden">
        <div class="flex flex-wrap items-center gap-1 border-b border-slate-100 bg-slate-50/60 px-4 pt-3 dark:border-slate-800 dark:bg-slate-950/40" role="tablist">
          <.tab_button active={@active_tab == "ai"} tab="ai" label="AI Research Memo" badge={length(@reports)} />
          <.tab_button active={@active_tab == "fundamentals"} tab="fundamentals" label="Fundamentals & SEC" />
          <.tab_button active={@active_tab == "news"} tab="news" label="News & Sentiment" badge={length(@news_items)} />
          <.tab_button active={@active_tab == "position"} tab="position" label="Position & Trades" badge={length(@trades)} />
        </div>

        <div class="p-5">
          <!-- TAB 1: AI RESEARCH MEMO -->
          <div :if={@active_tab == "ai"} class="space-y-5">
            <!-- Research Prompt Bar -->
            <form phx-submit="run_research" class="flex flex-col sm:flex-row items-stretch sm:items-center gap-2.5">
              <input
                type="text"
                name="question"
                value={@research_question}
                placeholder={"Ask #{@ai_engine.label} a specific question about #{@ticker} (optional)…"}
                class="h-11 flex-1 rounded-xl border border-slate-300/90 bg-white px-3.5 text-sm text-slate-900 placeholder:text-slate-400 focus:border-brand-500 focus:outline-none focus:ring-2 focus:ring-brand-500/20 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
              />
              <button
                type="submit"
                disabled={@research_running}
                class="h-11 shrink-0 rounded-xl bg-brand-600 px-5 text-sm font-semibold text-white shadow-xs transition hover:bg-brand-700 disabled:opacity-60 cursor-pointer"
              >
                {if @research_running, do: "Agent working…", else: "Analyze with #{@ai_engine.label}"}
              </button>
            </form>

            <!-- Research Error -->
            <.modal_alert :if={@research_error} tone={:error} message={@research_error} />

            <!-- Live Streaming Agent Steps -->
            <div :if={@research_running} role="status" class="rounded-2xl border border-brand-200 bg-brand-50/50 p-4 dark:border-brand-800/70 dark:bg-brand-950/20">
              <div class="flex items-center gap-2.5 text-sm font-semibold text-brand-800 dark:text-brand-300">
                <span class="size-3.5 rounded-full border-2 border-brand-600 border-r-transparent animate-spin"></span>
                AI Agent researching {@ticker} company &amp; technicals…
              </div>
              <ol class="mt-3 space-y-1.5 text-xs text-slate-600 dark:text-slate-300">
                <li :for={step <- @research_steps} class="flex items-center gap-2">
                  <span class="size-1.5 rounded-full bg-brand-500 shrink-0"></span>
                  <span>{step.label}</span>
                </li>
              </ol>
            </div>

            <!-- Past Reports Switcher -->
            <div :if={length(@reports) > 1} class="flex flex-wrap items-center gap-2 text-xs">
              <span class="font-semibold text-slate-500 dark:text-slate-400">Saved reports:</span>
              <button
                :for={r <- @reports}
                type="button"
                phx-click="select_report"
                phx-value-id={r.id}
                class={[
                  "rounded-full border px-2.5 py-1 font-medium transition cursor-pointer",
                  if(@active_report && @active_report.id == r.id,
                    do: "border-brand-500 bg-brand-50 text-brand-700 dark:bg-brand-950/50 dark:text-brand-300",
                    else: "border-slate-200 text-slate-600 hover:bg-slate-50 dark:border-slate-700 dark:text-slate-400"
                  )
                ]}
              >
                {action_label(r.action)} · {format_date(r.created_at)}
              </button>
            </div>

            <!-- Rendered AI Research Memo -->
            <%= if @active_report && @active_memo do %>
              <div class="space-y-5">
                <!-- Verdict Hero Card -->
                <div class="rounded-2xl border border-slate-200 bg-slate-50/70 p-5 dark:border-slate-800 dark:bg-slate-950/40">
                  <div class="flex flex-wrap items-center justify-between gap-3">
                    <div class="flex flex-wrap items-center gap-2.5">
                      <span class={["inline-flex rounded-full px-3.5 py-1 text-sm font-bold", action_badge_class(@active_report.action)]}>
                        {action_label(@active_report.action)}
                      </span>
                      <span class="rounded-full bg-white px-3 py-1 text-xs font-semibold text-slate-700 ring-1 ring-slate-200 dark:bg-slate-900 dark:text-slate-200 dark:ring-slate-700">
                        Conviction: {String.capitalize(@active_report.conviction)}
                      </span>
                      <span :if={@active_report.fair_value_low && @active_report.fair_value_high} class="rounded-full bg-white px-3 py-1 text-xs font-semibold tabular-nums text-slate-700 ring-1 ring-slate-200 dark:bg-slate-900 dark:text-slate-200 dark:ring-slate-700">
                        Fair Value: {format_money(@active_report.fair_value_low, @active_report.currency)} – {format_money(@active_report.fair_value_high, @active_report.currency)}
                      </span>
                    </div>
                    <div class="text-xs text-slate-500 dark:text-slate-400">
                      {String.capitalize(@active_report.provider)} ({@active_report.model}) · {format_date(@active_report.created_at)}
                    </div>
                  </div>

                  <p class="mt-4 text-sm leading-relaxed text-slate-800 dark:text-slate-200">
                    {@active_report.summary}
                  </p>

                  <div :if={@active_memo["suggested_sizing"] not in [nil, ""]} class="mt-4 rounded-xl border border-brand-200/80 bg-brand-50/60 px-3.5 py-2.5 text-xs text-brand-900 dark:border-brand-900/60 dark:bg-brand-950/30 dark:text-brand-200">
                    <strong class="font-semibold">Position Sizing &amp; Pacing:</strong> {@active_memo["suggested_sizing"]}
                  </div>
                </div>

                <!-- 4 Narrative Analysis Cards -->
                <div class="grid gap-4 md:grid-cols-2">
                  <.memo_section title="Company & Competitive Moat" body={@active_memo["company_overview"]} />
                  <.memo_section title="Valuation & Balance Sheet" body={@active_memo["valuation_analysis"]} />
                  <.memo_section title="Technical Trend & Timing" body={@active_memo["technical_timing"]} />
                  <.memo_section title="Your Investor Profile Fit" body={@active_memo["portfolio_fit"]} />
                </div>

                <!-- Bull vs Bear 2-Column Grid -->
                <div class="grid gap-4 md:grid-cols-2">
                  <div class="rounded-xl border border-emerald-200/70 bg-emerald-50/40 p-4 dark:border-emerald-900/50 dark:bg-emerald-950/20">
                    <h3 class="text-xs font-bold uppercase tracking-wider text-emerald-700 dark:text-emerald-400">Bull Case</h3>
                    <ul class="mt-2.5 space-y-1.5 text-xs text-slate-700 dark:text-slate-300">
                      <li :for={pt <- @active_memo["bull_case"] || []} class="flex gap-2">
                        <span class="text-emerald-600 font-bold">+</span><span>{pt}</span>
                      </li>
                    </ul>
                  </div>

                  <div class="rounded-xl border border-rose-200/70 bg-rose-50/40 p-4 dark:border-rose-900/50 dark:bg-rose-950/20">
                    <h3 class="text-xs font-bold uppercase tracking-wider text-rose-700 dark:text-rose-400">Bear Case</h3>
                    <ul class="mt-2.5 space-y-1.5 text-xs text-slate-700 dark:text-slate-300">
                      <li :for={pt <- @active_memo["bear_case"] || []} class="flex gap-2">
                        <span class="text-rose-600 font-bold">−</span><span>{pt}</span>
                      </li>
                    </ul>
                  </div>
                </div>

                <!-- Catalysts & Risks -->
                <div :if={(@active_memo["catalysts"] || []) != [] or (@active_memo["risks"] || []) != []} class="grid gap-4 md:grid-cols-2">
                  <div class="rounded-xl border border-slate-200 p-4 dark:border-slate-800">
                    <h3 class="text-xs font-bold uppercase tracking-wider text-sky-700 dark:text-sky-400">Upcoming Catalysts</h3>
                    <ul class="mt-2 space-y-1 text-xs text-slate-600 dark:text-slate-300 list-disc pl-4">
                      <li :for={c <- @active_memo["catalysts"] || []}>{c}</li>
                    </ul>
                  </div>
                  <div class="rounded-xl border border-slate-200 p-4 dark:border-slate-800">
                    <h3 class="text-xs font-bold uppercase tracking-wider text-amber-700 dark:text-amber-400">Key Risks to Monitor</h3>
                    <ul class="mt-2 space-y-1 text-xs text-slate-600 dark:text-slate-300 list-disc pl-4">
                      <li :for={r <- @active_memo["risks"] || []}>{r}</li>
                    </ul>
                  </div>
                </div>

                <!-- Sources -->
                <div :if={(@active_memo["sources"] || []) != []} class="rounded-xl border border-slate-200 p-4 dark:border-slate-800">
                  <h3 class="text-xs font-bold uppercase tracking-wider text-slate-500 dark:text-slate-400">Cited Sources</h3>
                  <div class="mt-2 flex flex-wrap gap-2">
                    <a
                      :for={src <- @active_memo["sources"] || []}
                      href={src["url"]}
                      target="_blank"
                      rel="noopener noreferrer"
                      class="inline-flex items-center gap-1 rounded-lg bg-slate-100 px-2.5 py-1 text-xs font-medium text-slate-700 hover:text-brand-600 dark:bg-slate-800 dark:text-slate-300 dark:hover:text-brand-400"
                    >
                      {src["title"]} ↗
                    </a>
                  </div>
                </div>

                <!-- Persistent Informational Disclaimer -->
                <p class="rounded-xl border border-slate-200/80 bg-slate-50 px-3.5 py-2.5 text-[11px] text-slate-500 dark:border-slate-800 dark:bg-slate-950/60 dark:text-slate-400">
                  {@active_memo["disclaimer"] || Memo.disclaimer()}
                </p>
              </div>
            <% else %>
              <div :if={!@research_running} class="rounded-2xl border border-dashed border-slate-200 py-10 text-center dark:border-slate-800">
                <p class="text-sm font-semibold text-slate-800 dark:text-slate-200">No AI research memo for {@ticker} yet</p>
                <p class="mt-1 text-xs text-slate-500 dark:text-slate-400 max-w-md mx-auto">
                  Click <strong>Run AI Research</strong> to launch the multi-tool agent — it will inspect technicals, company fundamentals, SEC filings, recent news, and your personal Investor Profile to generate a tailored Buy / Hold / Trim / Sell memo.
                </p>
              </div>
            <% end %>
          </div>

          <!-- TAB 2: COMPANY FUNDAMENTALS & SEC FILINGS -->
          <div :if={@active_tab == "fundamentals"} class="space-y-6">
            <div :if={@fundamentals_loading} role="status" class="flex items-center gap-2 text-xs text-slate-500">
              <span class="size-3.5 rounded-full border-2 border-brand-500 border-r-transparent animate-spin"></span>
              Loading company fundamentals &amp; valuation multiples…
            </div>

            <.modal_alert :if={@fundamentals_error} tone={:warning} message={@fundamentals_error} />

            <%= if @fundamentals do %>
              <div class="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
                <.metric_tile label="Market Cap" value={format_compact_money(@fundamentals.valuation.market_cap, @fundamentals.currency)} />
                <.metric_tile label="Trailing P/E" value={format_ratio(@fundamentals.valuation.trailing_pe)} />
                <.metric_tile label="Price / Book" value={format_ratio(@fundamentals.valuation.price_to_book)} />
                <.metric_tile label="EV / EBITDA" value={format_ratio(@fundamentals.valuation.ev_to_ebitda)} />
                <.metric_tile label="Revenue Growth" value={format_pct(@fundamentals.financials.revenue_growth)} />
                <.metric_tile label="Gross / Op Margin" value={"#{format_plain_pct(@fundamentals.financials.gross_margins)} / #{format_plain_pct(@fundamentals.financials.operating_margins)}"} />
                <.metric_tile label="Net Margin / ROE" value={"#{format_plain_pct(@fundamentals.financials.profit_margins)} / #{format_plain_pct(@fundamentals.financials.return_on_equity)}"} />
                <.metric_tile label="Free Cash Flow" value={format_compact_money(@fundamentals.financials.free_cashflow, @fundamentals.currency)} />
                <.metric_tile label="Cash vs Debt" value={"#{format_compact_money(@fundamentals.financials.total_cash, @fundamentals.currency)} / #{format_compact_money(@fundamentals.financials.total_debt, @fundamentals.currency)}"} />
                <.metric_tile label="Debt / Equity" value={format_plain_pct(@fundamentals.financials.debt_to_equity)} />
                <.metric_tile label="Current Ratio" value={format_ratio(@fundamentals.financials.current_ratio)} />
                <.metric_tile label="52W Range" value={"#{format_money(@fundamentals.valuation.fifty_two_week_low, @fundamentals.currency)} – #{format_money(@fundamentals.valuation.fifty_two_week_high, @fundamentals.currency)}"} />
              </div>

              <!-- Multi-Year Financial History (SEC GAAP or Yahoo Annual History) -->
              <% annual_rows = if(@sec_data && @sec_data.available && @sec_data.annual_financials != [], do: @sec_data.annual_financials, else: @fundamentals.annual_history || []) %>
              <div :if={annual_rows != []} class="overflow-hidden rounded-xl border border-slate-200 dark:border-slate-800">
                <div class="bg-slate-50/70 px-4 py-2.5 text-xs font-semibold uppercase tracking-wide text-slate-500 dark:bg-slate-950/40 dark:text-slate-400">
                  Annual Financial Trajectory ({if @sec_data && @sec_data.available, do: "SEC EDGAR GAAP", else: "Yahoo Financials"})
                </div>
                <div class="overflow-x-auto">
                  <table class="min-w-full divide-y divide-slate-100 text-xs dark:divide-slate-800">
                    <thead class="text-slate-500 dark:text-slate-400">
                      <tr>
                        <th class="px-4 py-2 text-left">Fiscal Year</th>
                        <th class="px-4 py-2 text-right">Revenue</th>
                        <th class="px-4 py-2 text-right">Net Income</th>
                        <th class="px-4 py-2 text-right">Cash Flow</th>
                      </tr>
                    </thead>
                    <tbody class="divide-y divide-slate-100 tabular-nums dark:divide-slate-800">
                      <tr :for={row <- annual_rows}>
                        <td class="px-4 py-2 font-semibold text-slate-900 dark:text-white">{row.period}</td>
                        <td class="px-4 py-2 text-right text-slate-700 dark:text-slate-300">{format_compact_money(row[:revenue], @fundamentals.currency)}</td>
                        <td class="px-4 py-2 text-right text-slate-700 dark:text-slate-300">{format_compact_money(row[:net_income], @fundamentals.currency)}</td>
                        <td class="px-4 py-2 text-right text-slate-700 dark:text-slate-300">{format_compact_money(row[:operating_cash_flow] || row[:free_cashflow], @fundamentals.currency)}</td>
                      </tr>
                    </tbody>
                  </table>
                </div>
              </div>
            <% end %>

            <!-- SEC EDGAR Filings -->
            <div class="rounded-xl border border-slate-200 p-4 dark:border-slate-800">
              <div class="flex items-center justify-between">
                <h3 class="text-xs font-bold uppercase tracking-wider text-slate-600 dark:text-slate-300">SEC EDGAR Filings</h3>
                <span :if={@sec_data && @sec_data.cik} class="text-[11px] font-mono text-slate-400">CIK {@sec_data.cik}</span>
              </div>

              <p :if={@sec_loading} class="mt-2 text-xs text-slate-500">Checking SEC EDGAR…</p>

              <%= if @sec_data do %>
                <%= if @sec_data.available and @sec_data.filings != [] do %>
                  <div class="mt-3 divide-y divide-slate-100 dark:divide-slate-800">
                    <a
                      :for={f <- Enum.take(@sec_data.filings, 8)}
                      href={f.url}
                      target="_blank"
                      rel="noopener noreferrer"
                      class="flex items-center justify-between py-2 text-xs hover:text-brand-600 dark:hover:text-brand-400"
                    >
                      <div class="flex items-center gap-2.5">
                        <span class="rounded bg-slate-100 px-2 py-0.5 font-bold text-slate-700 dark:bg-slate-800 dark:text-slate-200">{f.form}</span>
                        <span class="text-slate-700 dark:text-slate-300">{f.description}</span>
                      </div>
                      <span class="tabular-nums text-slate-400">Filed {f.filing_date} ↗</span>
                    </a>
                  </div>
                <% else %>
                  <p class="mt-2 text-xs text-slate-500 dark:text-slate-400">
                    {@sec_data.reason || "No SEC EDGAR filings available for this issuer."}
                  </p>
                <% end %>
              <% end %>
            </div>
          </div>

          <!-- TAB 3: NEWS & SENTIMENT -->
          <div :if={@active_tab == "news"} class="space-y-3">
            <p :if={@news_loading} class="text-xs text-slate-500">Scanning Yahoo Finance &amp; Google News…</p>

            <%= if @news_items == [] and not @news_loading do %>
              <p class="py-8 text-center text-xs text-slate-500 dark:text-slate-400">No recent news headlines found for {@ticker}.</p>
            <% else %>
              <a
                :for={item <- @news_items}
                href={item.link}
                target="_blank"
                rel="noopener noreferrer"
                class="block rounded-xl border border-slate-200/80 p-3.5 transition hover:border-brand-300 hover:bg-slate-50/70 dark:border-slate-800 dark:hover:border-brand-700 dark:hover:bg-slate-800/40"
              >
                <p class="text-sm font-semibold text-slate-900 dark:text-white">{item.title} ↗</p>
                <div class="mt-1.5 flex items-center gap-2 text-[11px] text-slate-500 dark:text-slate-400">
                  <span class="font-medium text-slate-700 dark:text-slate-300">{item.publisher}</span>
                  <span>·</span>
                  <span>{format_date(item.published_at)}</span>
                  <span class="rounded bg-slate-100 px-1.5 py-0.5 text-[10px] uppercase dark:bg-slate-800">{item.source}</span>
                </div>
              </a>
            <% end %>
          </div>

          <!-- TAB 4: POSITION & TRADE HISTORY -->
          <div :if={@active_tab == "position"} class="space-y-5">
            <%= if @position do %>
              <div class="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
                <.metric_tile label="Shares Held" value={format_qty(@position.quantity)} />
                <.metric_tile label="Average Cost" value={format_money(@position.avg_cost, @position.currency)} />
                <.metric_tile label="Position Value" value={format_money(@position.position_value, @position.currency)} />
                <.metric_tile label="Unrealized P&L" value={if @position.unrealized_pnl, do: "#{format_signed_money(@position.unrealized_pnl, @position.currency)} (#{format_pct(@position.unrealized_pnl_pct)})", else: "—"} />
              </div>
            <% else %>
              <div class="rounded-xl border border-dashed border-slate-200 p-5 text-center text-xs text-slate-500 dark:border-slate-800 dark:text-slate-400">
                You do not currently hold {@ticker}. Use <strong>Buy / Sell</strong> above to open a position synced with Wanaka Personal Financial.
              </div>
            <% end %>

            <div class="overflow-hidden rounded-xl border border-slate-200 dark:border-slate-800">
              <div class="flex items-center justify-between bg-slate-50/70 px-4 py-2.5 dark:bg-slate-950/40">
                <span class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                  Trade History ({length(@trades)})
                </span>
                <button
                  type="button"
                  phx-click="open_trade_modal"
                  phx-value-side="buy"
                  class="text-xs font-semibold text-brand-600 hover:underline dark:text-brand-400 cursor-pointer"
                >
                  + Record trade
                </button>
              </div>
              <%= if @trades == [] do %>
                <p class="p-6 text-center text-xs text-slate-500 dark:text-slate-400">No trades logged for {@ticker} yet.</p>
              <% else %>
                <table class="min-w-full divide-y divide-slate-100 text-xs dark:divide-slate-800">
                  <thead class="text-slate-500 dark:text-slate-400">
                    <tr>
                      <th class="px-4 py-2 text-left">Date</th>
                      <th class="px-4 py-2 text-left">Side</th>
                      <th class="px-4 py-2 text-right">Shares</th>
                      <th class="px-4 py-2 text-right">Price</th>
                      <th class="px-4 py-2 text-left">Thesis Note</th>
                    </tr>
                  </thead>
                  <tbody class="divide-y divide-slate-100 tabular-nums dark:divide-slate-800">
                    <tr :for={t <- @trades}>
                      <td class="px-4 py-2 text-slate-600 dark:text-slate-300">{format_date(t.executed_at)}</td>
                      <td class="px-4 py-2">
                        <span class={[
                          "rounded-full px-2 py-0.5 font-semibold uppercase",
                          t.side == "buy" && "bg-emerald-50 text-emerald-700 dark:bg-emerald-950/50 dark:text-emerald-300",
                          t.side == "sell" && "bg-rose-50 text-rose-700 dark:bg-rose-950/50 dark:text-rose-300"
                        ]}>
                          {t.side}
                        </span>
                      </td>
                      <td class="px-4 py-2 text-right font-medium text-slate-900 dark:text-white">{format_qty(t.quantity)}</td>
                      <td class="px-4 py-2 text-right font-medium text-slate-900 dark:text-white">{format_money(t.price, t.currency)}</td>
                      <td class="px-4 py-2 text-slate-500 dark:text-slate-400">{t.thesis_note || "—"}</td>
                    </tr>
                  </tbody>
                </table>
              <% end %>
            </div>
          </div>
        </div>
      </div>

      <!-- BUY / SELL MODAL SHEET -->
      <%= if @modal == :trade do %>
        <.modal_sheet
          id="workbench-trade-modal"
          title={if @trade_side == "buy", do: "Buy #{@ticker}", else: "Sell #{@ticker}"}
          subtitle="Updates your Wanaka Personal Financial holding & valuation automatically and logs cost basis."
          icon={:chart}
          tone={if @trade_side == "buy", do: :emerald, else: :rose}
          size={:md}
          form_id="workbench-trade-form"
          form_submit="submit_trade"
          form_change="trade_form_change"
        >
          <.modal_alert :if={@modal_error} tone={:error} message={@modal_error} />

          <input type="hidden" name="side" value={@trade_side} />

          <div class="grid grid-cols-2 gap-2">
            <button
              type="button"
              phx-click="set_trade_side"
              phx-value-side="buy"
              class={[
                "h-11 rounded-xl border text-sm font-semibold transition cursor-pointer",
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
                "h-11 rounded-xl border text-sm font-semibold transition cursor-pointer",
                @trade_side == "sell" && "border-rose-500 bg-rose-50 text-rose-700 ring-2 ring-rose-500/20 dark:bg-rose-500/15 dark:text-rose-300",
                @trade_side != "sell" && "border-slate-200 bg-white text-slate-600 dark:border-slate-800 dark:bg-slate-950 dark:text-slate-300"
              ]}
            >
              Sell shares
            </button>
          </div>

          <div class="grid gap-4 sm:grid-cols-2">
            <div>
              <div class="flex h-6 items-center justify-between">
                <label for="wb_qty" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">Shares</label>
                <span :if={@position} class="text-[11px] tabular-nums text-slate-400">Held: {format_qty(@position.quantity)}</span>
              </div>
              <input id="wb_qty" name="quantity" type="number" step="any" min="0.000001" required value={@trade_qty} placeholder="10" class={modal_input_class()} />
            </div>

            <div>
              <div class="flex h-6 items-center justify-between">
                <label for="wb_price" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">Price / share</label>
                <button :if={@live_price} type="button" phx-click="use_live_price" class="text-[11px] font-semibold text-brand-600 hover:underline dark:text-brand-400 cursor-pointer">
                  Use live ({format_money(@live_price, @currency)})
                </button>
              </div>
              <input id="wb_price" name="price" type="number" step="any" min="0" required value={@trade_price} placeholder="0.00" class={modal_input_class()} />
            </div>
          </div>

          <div class="grid gap-4 sm:grid-cols-3">
            <div>
              <div class="flex h-5 items-center justify-between">
                <label for="wb_curr" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">Currency</label>
              </div>
              <select id="wb_curr" name="currency" class={modal_select_class()}>
                <option :for={curr <- supported_currencies()} value={curr} selected={curr == @trade_currency}>{curr}</option>
              </select>
            </div>

            <div>
              <div class="flex h-5 items-center justify-between">
                <label for="wb_fees" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">Fees</label>
              </div>
              <input id="wb_fees" name="fees" type="number" step="any" min="0" value={@trade_fees} class={modal_input_class()} />
            </div>

            <div>
              <div class="flex h-5 items-center justify-between">
                <label for="wb_date" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">Trade date</label>
              </div>
              <input id="wb_date" name="executed_at" type="date" required value={@trade_date} class={modal_input_class()} />
            </div>
          </div>

          <div>
            <div class="flex h-5 items-center justify-between">
              <label for="wb_note" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">Thesis note</label>
              <span class="text-[11px] text-slate-400">Optional</span>
            </div>
            <textarea id="wb_note" name="thesis_note" rows="2" placeholder="Why are you buying or selling now?" class={modal_textarea_class()}></textarea>
          </div>

          <!-- Live Trade Preview -->
          <div :if={@trade_preview} class="rounded-xl border border-slate-200 bg-slate-50/70 px-4 py-3 text-xs tabular-nums dark:border-slate-800 dark:bg-slate-950/40">
            <div class="flex items-center justify-between">
              <span class="text-slate-500 dark:text-slate-400">Estimated trade total (incl. fees)</span>
              <span class="font-bold text-slate-900 dark:text-white">{format_money(@trade_preview.net, @trade_currency)}</span>
            </div>
            <div class="mt-1 flex items-center justify-between">
              <span class="text-slate-500 dark:text-slate-400">Resulting share balance</span>
              <span class="font-semibold text-slate-800 dark:text-slate-200">{format_qty(@trade_preview.new_shares)} shares</span>
            </div>
          </div>

          <:footer>
            <button type="button" phx-click="close_modal" class={modal_cancel_button_class()}>Cancel</button>
            <button type="submit" class={modal_primary_button_class()}>
              {if @trade_side == "buy", do: "Confirm Buy", else: "Confirm Sell"}
            </button>
          </:footer>
        </.modal_sheet>
      <% end %>
    </div>
    """
  end

  attr :active, :boolean, required: true
  attr :tab, :string, required: true
  attr :label, :string, required: true
  attr :badge, :integer, default: nil

  defp tab_button(assigns) do
    ~H"""
    <button
      type="button"
      role="tab"
      aria-selected={to_string(@active)}
      phx-click="set_tab"
      phx-value-tab={@tab}
      class={[
        "inline-flex items-center gap-1.5 border-b-2 px-3.5 py-2.5 text-xs font-semibold transition cursor-pointer",
        if(@active,
          do: "border-brand-600 text-brand-700 dark:border-brand-400 dark:text-brand-300",
          else: "border-transparent text-slate-500 hover:text-slate-800 dark:text-slate-400 dark:hover:text-slate-200"
        )
      ]}
    >
      <span>{@label}</span>
      <span :if={is_integer(@badge) and @badge > 0} class="rounded-full bg-slate-200/80 px-1.5 py-0.5 text-[10px] font-bold tabular-nums text-slate-700 dark:bg-slate-800 dark:text-slate-300">
        {@badge}
      </span>
    </button>
    """
  end

  attr :title, :string, required: true
  attr :body, :string, default: ""

  defp memo_section(assigns) do
    ~H"""
    <div :if={is_binary(@body) and String.trim(@body) != ""} class="rounded-xl border border-slate-200 p-4 dark:border-slate-800">
      <h3 class="text-xs font-bold uppercase tracking-wider text-slate-500 dark:text-slate-400">{@title}</h3>
      <p class="mt-2 text-xs leading-relaxed text-slate-700 dark:text-slate-300">{@body}</p>
    </div>
    """
  end

  attr :label, :string, required: true
  attr :value, :string, required: true

  defp metric_tile(assigns) do
    ~H"""
    <div class="rounded-xl border border-slate-200/90 bg-slate-50/50 px-3.5 py-3 dark:border-slate-800 dark:bg-slate-950/40">
      <p class="text-[11px] font-semibold uppercase tracking-wide text-slate-400">{@label}</p>
      <p class="mt-1 text-sm font-bold tabular-nums text-slate-900 dark:text-white">{@value}</p>
    </div>
    """
  end
end
