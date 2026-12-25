defmodule EquityDashboardWeb.ChartComponents do
  @moduledoc """
  Reusable financial visualization components:
  - `equity_candle_chart/1` + `build_candle_payload/3` for TradingView Lightweight Charts v5
    (candlesticks, volume, SMA 20/50/200, Bollinger Bands, cost basis, Buy/Sell trade markers,
    support/resistance levels, synchronized RSI-14 and MACD sub-panes).
  - `portfolio_allocation_chart/1` for SVG equity concentration donut & target vs actual bar.
  """

  use Phoenix.Component

  alias EquityDashboardWeb.Format

  @timeframes [
    {"5d", "5D"},
    {"1mo", "1M"},
    {"3mo", "3M"},
    {"6mo", "6M"},
    {"1y", "1Y"},
    {"2y", "2Y"},
    {"5y", "5Y"}
  ]

  @donut_palette [
    "#10b981",
    "#0ea5e9",
    "#8b5cf6",
    "#f59e0b",
    "#ec4899",
    "#14b8a6",
    "#6366f1",
    "#64748b"
  ]

  @doc """
  Builds the JSON-ready payload consumed by the `EquityCandleChart` JS hook.
  """
  def build_candle_payload(chart, technicals, opts \\ []) when is_map(chart) and is_map(technicals) do
    avg_cost = Keyword.get(opts, :avg_cost)
    trades = Keyword.get(opts, :trades, [])

    bars =
      Enum.map(chart.bars, fn b ->
        %{
          time: b.time,
          open: b.open,
          high: b.high,
          low: b.low,
          close: b.close,
          volume: b.volume
        }
      end)

    %{
      ticker: chart.ticker,
      currency: chart.currency,
      timeframe: chart.timeframe,
      bars: bars,
      series: technicals.series,
      avg_cost: if(is_number(avg_cost) and avg_cost > 0, do: Float.round(avg_cost * 1.0, 4), else: nil),
      support_levels: technicals.support_levels || [],
      resistance_levels: technicals.resistance_levels || [],
      trade_markers: build_trade_markers(chart.bars, trades)
    }
  end

  @doc """
  Maps Buy/Sell trades onto the nearest matching trading bar in `bars` and returns
  chronologically sorted TradingView Lightweight Charts v5 markers.
  """
  def build_trade_markers([], _trades), do: []
  def build_trade_markers(_bars, []), do: []

  def build_trade_markers(bars, trades) when is_list(bars) and is_list(trades) do
    # Only attach date-aligned markers for daily/weekly string-date bars
    if is_binary(hd(bars).time) do
      bar_dates = Enum.map(bars, & &1.time)
      min_date = hd(bar_dates)
      max_date = List.last(bar_dates)

      trades
      |> Enum.flat_map(fn t ->
        trade_date =
          case t.executed_at do
            %Date{} = d -> Date.to_iso8601(d)
            s when is_binary(s) -> s
            _ -> nil
          end

        if is_binary(trade_date) and trade_date >= min_date and trade_date <= max_date do
          matched_time = Enum.find(bar_dates, &(&1 >= trade_date)) || max_date
          qty = to_float(t.quantity)
          qty_txt = if qty == trunc(qty), do: Integer.to_string(trunc(qty)), else: :erlang.float_to_binary(qty, decimals: 2)
          is_buy = to_string(t.side) == "buy"

          [
            %{
              time: matched_time,
              position: if(is_buy, do: "belowBar", else: "aboveBar"),
              color: if(is_buy, do: "#059669", else: "#e11d48"),
              shape: if(is_buy, do: "arrowUp", else: "arrowDown"),
              text: if(is_buy, do: "B #{qty_txt}", else: "S #{qty_txt}")
            }
          ]
        else
          []
        end
      end)
      |> Enum.sort_by(& &1.time)
    else
      []
    end
  end

  defp to_float(%Decimal{} = d), do: Decimal.to_float(d)
  defp to_float(n) when is_number(n), do: n * 1.0
  defp to_float(_), do: 0.0

  # ------------------------------------------------------------------ Interactive Candle Chart Component

  attr :id, :string, required: true
  attr :payload, :map, default: nil
  attr :timeframe, :string, default: "1y"
  attr :overlays, :map, default: %{sma: true, bollinger: false, position: true, levels: false, rsi: true, macd: true}
  attr :loading, :boolean, default: false
  attr :error, :string, default: nil
  attr :on_timeframe, :string, default: "set_timeframe"
  attr :on_toggle_overlay, :string, default: "toggle_overlay"

  def equity_candle_chart(assigns) do
    assigns =
      assigns
      |> assign(:timeframes, @timeframes)
      |> assign(:encoded_payload, if(assigns.payload, do: Jason.encode!(assigns.payload), else: nil))
      |> assign(:encoded_overlays, Jason.encode!(assigns.overlays))

    ~H"""
    <div class="rounded-2xl border border-slate-200 dark:border-slate-800 bg-white dark:bg-slate-900 shadow-xs overflow-hidden">
      <!-- Chart Controls Toolbar -->
      <div class="flex flex-wrap items-center justify-between gap-3 px-4 py-3 border-b border-slate-100 dark:border-slate-800">
        <!-- Timeframe Pills -->
        <div class="inline-flex items-center rounded-xl bg-slate-100 dark:bg-slate-800 p-1 gap-0.5" role="group" aria-label="Chart timeframe">
          <button
            :for={{tf_val, tf_label} <- @timeframes}
            type="button"
            phx-click={@on_timeframe}
            phx-value-timeframe={tf_val}
            class={[
              "px-2.5 py-1 rounded-lg text-xs font-semibold tabular-nums transition-colors cursor-pointer",
              if(@timeframe == tf_val,
                do: "bg-white dark:bg-slate-900 text-brand-600 dark:text-brand-400 shadow-xs",
                else: "text-slate-600 dark:text-slate-400 hover:text-slate-900 dark:hover:text-slate-200"
              )
            ]}
          >
            {tf_label}
          </button>
        </div>

        <!-- Overlay & Sub-Pane Toggle Chips -->
        <div class="flex flex-wrap items-center gap-1.5" role="group" aria-label="Technical overlays">
          <.overlay_chip active={Map.get(@overlays, :sma, true)} event={@on_toggle_overlay} key="sma" label="SMA 20/50/200" />
          <.overlay_chip active={Map.get(@overlays, :bollinger, false)} event={@on_toggle_overlay} key="bollinger" label="Bollinger" />
          <.overlay_chip active={Map.get(@overlays, :position, true)} event={@on_toggle_overlay} key="position" label="Cost & Trades" />
          <.overlay_chip active={Map.get(@overlays, :levels, false)} event={@on_toggle_overlay} key="levels" label="S/R Levels" />
          <.overlay_chip active={Map.get(@overlays, :rsi, true)} event={@on_toggle_overlay} key="rsi" label="RSI(14)" />
          <.overlay_chip active={Map.get(@overlays, :macd, true)} event={@on_toggle_overlay} key="macd" label="MACD" />
        </div>
      </div>

      <!-- Legend + Live Crosshair OHLCV Bar -->
      <div class="flex flex-wrap items-center justify-between gap-2 px-4 py-2 bg-slate-50/70 dark:bg-slate-950/40 border-b border-slate-100 dark:border-slate-800 text-[11px]">
        <div class="flex flex-wrap items-center gap-3 text-slate-500 dark:text-slate-400">
          <span :if={Map.get(@overlays, :sma, true)} class="inline-flex items-center gap-1">
            <span class="size-2 rounded-full bg-sky-500"></span>SMA 20
          </span>
          <span :if={Map.get(@overlays, :sma, true)} class="inline-flex items-center gap-1">
            <span class="size-2 rounded-full bg-amber-500"></span>SMA 50
          </span>
          <span :if={Map.get(@overlays, :sma, true)} class="inline-flex items-center gap-1">
            <span class="size-2 rounded-full bg-violet-500"></span>SMA 200
          </span>
          <span :if={Map.get(@overlays, :position, true) && @payload && @payload.avg_cost} class="inline-flex items-center gap-1 text-emerald-600 dark:text-emerald-400 font-medium">
            <span class="w-3 border-t-2 border-dashed border-emerald-600"></span>Avg Cost
          </span>
        </div>

        <div id={"#{@id}-ohlcv"} class="flex flex-wrap items-center gap-3 tabular-nums text-slate-600 dark:text-slate-300" data-ohlcv-bar phx-update="ignore">
          <span class="text-slate-400">Hover chart for OHLCV</span>
        </div>
      </div>

      <!-- Chart Mount Area -->
      <div class="relative">
        <div
          :if={@loading}
          role="status"
          class="absolute inset-0 z-10 flex items-center justify-center bg-white/70 dark:bg-slate-900/70 backdrop-blur-[1px]"
        >
          <div class="inline-flex items-center gap-2 rounded-xl bg-white dark:bg-slate-800 px-3.5 py-2 text-xs font-medium text-slate-700 dark:text-slate-200 shadow-sm border border-slate-200 dark:border-slate-700">
            <span class="size-3.5 rounded-full border-2 border-brand-500 border-r-transparent animate-spin"></span>
            Loading chart data…
          </div>
        </div>

        <div :if={@error} class="p-8 text-center">
          <p class="text-sm font-medium text-rose-600 dark:text-rose-400">{@error}</p>
        </div>

        <div
          :if={!@error}
          id={@id}
          phx-hook="EquityCandleChart"
          data-chart-payload={@encoded_payload}
          data-overlays={@encoded_overlays}
          class="w-full"
        >
          <div id={"#{@id}-main"} data-main-pane phx-update="ignore" class="w-full h-[370px]"></div>

          <div
            data-rsi-wrap
            class={[
              "border-t border-slate-100 dark:border-slate-800 pt-1",
              if(!Map.get(@overlays, :rsi, true), do: "hidden")
            ]}
          >
            <div class="px-4 flex items-center justify-between text-[10px] font-semibold uppercase tracking-wide text-slate-400">
              <span>RSI (14)</span>
              <span class="tabular-nums">30 Oversold · 70 Overbought</span>
            </div>
            <div id={"#{@id}-rsi"} data-rsi-pane phx-update="ignore" class="w-full h-[112px]"></div>
          </div>

          <div
            data-macd-wrap
            class={[
              "border-t border-slate-100 dark:border-slate-800 pt-1",
              if(!Map.get(@overlays, :macd, true), do: "hidden")
            ]}
          >
            <div class="px-4 flex items-center justify-between text-[10px] font-semibold uppercase tracking-wide text-slate-400">
              <span>MACD (12, 26, 9)</span>
              <span class="flex items-center gap-2">
                <span class="text-sky-500">MACD</span>
                <span class="text-amber-500">Signal</span>
              </span>
            </div>
            <div id={"#{@id}-macd"} data-macd-pane phx-update="ignore" class="w-full h-[120px]"></div>
          </div>
        </div>
      </div>
    </div>
    """
  end

  attr :active, :boolean, required: true
  attr :event, :string, required: true
  attr :key, :string, required: true
  attr :label, :string, required: true

  defp overlay_chip(assigns) do
    ~H"""
    <button
      type="button"
      phx-click={@event}
      phx-value-overlay={@key}
      aria-pressed={to_string(@active)}
      class={[
        "px-2.5 py-1 rounded-full text-[11px] font-semibold transition-colors border cursor-pointer",
        if(@active,
          do: "bg-brand-50 dark:bg-brand-950/40 text-brand-700 dark:text-brand-300 border-brand-200 dark:border-brand-800",
          else: "bg-white dark:bg-slate-900 text-slate-500 dark:text-slate-400 border-slate-200 dark:border-slate-700 hover:border-slate-300 dark:hover:border-slate-600"
        )
      ]}
    >
      {@label}
    </button>
    """
  end

  # ------------------------------------------------------------------ Portfolio Allocation SVG Donut

  attr :positions, :list, required: true
  attr :total_equity_base, :float, required: true
  attr :base_currency, :string, required: true
  attr :actual_equity_pct, :float, default: nil
  attr :target_equity_pct, :integer, default: nil
  attr :allocation_gap_pct, :float, default: nil

  def portfolio_allocation_chart(assigns) do
    slices = build_donut_slices(assigns.positions)
    assigns = assign(assigns, :slices, slices)

    ~H"""
    <div class="rounded-2xl border border-slate-200 dark:border-slate-800 bg-white dark:bg-slate-900 p-5 shadow-xs">
      <div class="flex items-center justify-between gap-2 mb-4">
        <div>
          <h2 class="text-sm font-semibold text-slate-900 dark:text-white">Equity Concentration &amp; Target Mix</h2>
          <p class="text-xs text-slate-500 dark:text-slate-400">Weight across holdings and alignment with your Investor Profile</p>
        </div>
        <span :if={@target_equity_pct} class="inline-flex items-center rounded-full bg-brand-50 dark:bg-brand-950/40 px-2.5 py-1 text-xs font-semibold text-brand-700 dark:text-brand-300 tabular-nums">
          Target {@target_equity_pct}%
        </span>
      </div>

      <div :if={@slices == []} class="py-8 text-center text-xs text-slate-500 dark:text-slate-400 border border-dashed border-slate-200 dark:border-slate-800 rounded-xl">
        Add an equity holding to visualize concentration and allocation.
      </div>

      <div :if={@slices != []} class="grid grid-cols-1 md:grid-cols-12 gap-5 items-center">
        <!-- SVG Donut -->
        <div class="md:col-span-5 flex items-center justify-center">
          <div class="relative size-44">
            <svg viewBox="0 0 120 120" class="size-full -rotate-90" role="img" aria-label="Equity holdings concentration donut chart">
              <circle cx="60" cy="60" r="46" fill="none" stroke-width="14" class="stroke-slate-100 dark:stroke-slate-800" />
              <circle
                :for={slice <- @slices}
                cx="60"
                cy="60"
                r="46"
                fill="none"
                stroke={slice.color}
                stroke-width="14"
                stroke-dasharray={"#{slice.dash} #{slice.circumference}"}
                stroke-dashoffset={slice.offset}
              />
            </svg>
            <div class="absolute inset-0 flex flex-col items-center justify-center text-center px-3">
              <span class="text-[10px] font-semibold uppercase tracking-wide text-slate-400">Equities</span>
              <span class="text-sm font-bold text-slate-900 dark:text-white tabular-nums mt-0.5">
                {Format.format_money(@total_equity_base, @base_currency)}
              </span>
              <span class="text-[11px] text-slate-500 dark:text-slate-400 tabular-nums">
                {length(@positions)} {if length(@positions) == 1, do: "holding", else: "holdings"}
              </span>
            </div>
          </div>
        </div>

        <!-- Legend & Concentration List -->
        <div class="md:col-span-7 space-y-2.5">
          <div :for={slice <- @slices} class="flex items-center justify-between gap-3 text-xs">
            <div class="flex items-center gap-2 min-w-0">
              <span class="size-2.5 rounded-full shrink-0" style={"background-color: #{slice.color}"}></span>
              <span class="font-semibold text-slate-900 dark:text-white truncate">{slice.label}</span>
              <span
                :if={slice.weight_pct > 20.0 and slice.label != "Other"}
                class="inline-flex items-center rounded-full bg-amber-50 dark:bg-amber-950/40 px-1.5 py-0.5 text-[10px] font-semibold text-amber-700 dark:text-amber-300"
              >
                Concentrated
              </span>
            </div>
            <div class="flex items-center gap-3 shrink-0 tabular-nums">
              <span class="text-slate-500 dark:text-slate-400">{Format.format_money(slice.value_base, @base_currency)}</span>
              <span class="w-11 text-right font-semibold text-slate-900 dark:text-white">{:erlang.float_to_binary(slice.weight_pct * 1.0, decimals: 1)}%</span>
            </div>
          </div>

          <!-- Actual vs Target Equity Bar -->
          <div :if={is_number(@actual_equity_pct) and is_number(@target_equity_pct)} class="pt-3 mt-3 border-t border-slate-100 dark:border-slate-800">
            <div class="flex items-center justify-between text-xs mb-1.5">
              <span class="text-slate-500 dark:text-slate-400">Equities vs Total Portfolio</span>
              <span class="font-semibold text-slate-900 dark:text-white tabular-nums">
                {:erlang.float_to_binary(@actual_equity_pct * 1.0, decimals: 1)}% actual · {@target_equity_pct}% target
              </span>
            </div>
            <div class="relative h-2.5 w-full rounded-full bg-slate-100 dark:bg-slate-800 overflow-hidden">
              <div
                class="h-full rounded-full bg-gradient-to-r from-brand-500 to-sky-500 transition-all"
                style={"width: #{min(100.0, max(0.0, @actual_equity_pct))}%"}
              >
              </div>
              <div
                class="absolute top-0 bottom-0 w-0.5 bg-slate-900 dark:bg-white"
                style={"left: #{min(100, max(0, @target_equity_pct))}%"}
                title={"Investor Profile target: #{@target_equity_pct}%"}
              >
              </div>
            </div>
            <p :if={is_number(@allocation_gap_pct)} class="mt-1.5 text-[11px] text-slate-500 dark:text-slate-400 tabular-nums">
              <%= cond do %>
                <% @allocation_gap_pct > 2.0 -> %>
                  Overweight equities by +{Float.round(@allocation_gap_pct, 1)} pts vs your Investor Profile target.
                <% @allocation_gap_pct < -2.0 -> %>
                  Underweight equities by {Float.round(abs(@allocation_gap_pct), 1)} pts — room to add on pullbacks.
                <% true -> %>
                  Aligned within ±2 pts of your Investor Profile target equity weight.
              <% end %>
            </p>
          </div>
        </div>
      </div>
    </div>
    """
  end

  @doc false
  def build_donut_slices(positions) when is_list(positions) do
    positive = Enum.filter(positions, &(&1.position_base > 0))
    total = Enum.reduce(positive, 0.0, &(&1.position_base + &2))

    if total <= 0 do
      []
    else
      {top, rest} = Enum.split(positive, 7)

      grouped =
        Enum.map(top, fn p ->
          %{label: p.ticker, value_base: p.position_base, weight_pct: Float.round(p.position_base / total * 100.0, 1)}
        end) ++
          if rest != [] do
            other_val = Enum.reduce(rest, 0.0, &(&1.position_base + &2))
            [%{label: "Other", value_base: Float.round(other_val, 2), weight_pct: Float.round(other_val / total * 100.0, 1)}]
          else
            []
          end

      circumference = Float.round(2.0 * :math.pi() * 46.0, 2)

      {slices_rev, _acc_dash} =
        grouped
        |> Enum.with_index()
        |> Enum.reduce({[], 0.0}, fn {item, idx}, {acc, used} ->
          fraction = item.value_base / total
          dash = Float.round(max(1.5, fraction * circumference), 2)
          color = Enum.at(@donut_palette, rem(idx, length(@donut_palette)))

          slice =
            Map.merge(item, %{
              color: color,
              dash: dash,
              circumference: circumference,
              offset: Float.round(-used, 2)
            })

          {[slice | acc], used + dash}
        end)

      Enum.reverse(slices_rev)
    end
  end
end
