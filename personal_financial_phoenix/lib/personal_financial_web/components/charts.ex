defmodule PersonalFinancialWeb.Charts do
  @moduledoc """
  Pure server-rendered responsive SVG charts (`line_chart/1` and `bar_chart/1`)
  matching the React SPA dataviz styling (emerald series marks, subtle area wash,
  recessive horizontal gridlines, zero baseline, interactive native tooltips).
  """
  use Phoenix.Component

  import PersonalFinancialWeb.Format

  attr :points, :list, required: true
  attr :currency, :string, default: "USD"
  attr :label, :string, default: "History"

  def line_chart(assigns) do
    pts = assigns.points

    if length(pts) < 2 do
      ~H"""
      <div class="flex h-48 items-center justify-center rounded-lg border border-dashed border-slate-200 text-sm text-slate-400 dark:border-slate-800">
        Record at least 2 dates to display the chart.
      </div>
      """
    else
      width = 720.0
      height = 240.0
      pad_l = 70.0
      pad_r = 20.0
      pad_t = 18.0
      pad_b = 34.0
      plot_w = width - pad_l - pad_r
      plot_h = height - pad_t - pad_b

      vals = Enum.map(pts, &(&1.value * 1.0))
      min_v = Enum.min(vals)
      max_v = Enum.max(vals)
      span = max_v - min_v
      pad_v = if span == 0.0, do: max(abs(max_v) * 0.1, 10.0), else: span * 0.12
      y_min = min_v - pad_v
      y_max = max_v + pad_v
      y_range = max(y_max - y_min, 1.0)

      count = length(pts)

      coords =
        pts
        |> Enum.with_index()
        |> Enum.map(fn {p, idx} ->
          x = pad_l + idx / max(1, count - 1) * plot_w
          y = pad_t + (1.0 - (p.value - y_min) / y_range) * plot_h
          %{x: Float.round(x, 1), y: Float.round(y, 1), date: p.date, value: p.value}
        end)

      line_path =
        coords
        |> Enum.with_index()
        |> Enum.map_join(" ", fn {c, i} ->
          if i == 0, do: "M #{c.x} #{c.y}", else: "L #{c.x} #{c.y}"
        end)

      baseline_y = Float.round(pad_t + plot_h, 1)
      first_x = hd(coords).x
      last_x = List.last(coords).x
      area_path = "#{line_path} L #{last_x} #{baseline_y} L #{first_x} #{baseline_y} Z"

      ticks =
        for step <- 0..3 do
          v = y_min + step / 3.0 * y_range
          y = Float.round(pad_t + (1.0 - step / 3.0) * plot_h, 1)
          %{y: y, label: format_compact(v, assigns.currency)}
        end

      zero_y =
        if y_min < 0.0 and y_max > 0.0 do
          Float.round(pad_t + (1.0 - (0.0 - y_min) / y_range) * plot_h, 1)
        else
          nil
        end

      x_labels =
        [hd(coords), Enum.at(coords, div(count, 2)), List.last(coords)]
        |> Enum.uniq_by(& &1.date)

      assigns =
        assigns
        |> assign(:coords, coords)
        |> assign(:line_path, line_path)
        |> assign(:area_path, area_path)
        |> assign(:ticks, ticks)
        |> assign(:zero_y, zero_y)
        |> assign(:x_labels, x_labels)

      ~H"""
      <div class="w-full overflow-hidden">
        <svg viewBox="0 0 720 240" class="h-56 w-full" role="img" aria-label={@label}>
          <defs>
            <linearGradient id="wanakaAreaFill" x1="0" y1="0" x2="0" y2="1">
              <stop offset="0%" stop-color="#10b981" stop-opacity="0.18" />
              <stop offset="100%" stop-color="#10b981" stop-opacity="0.01" />
            </linearGradient>
          </defs>

          <%= for t <- @ticks do %>
            <line x1="70" y1={t.y} x2="700" y2={t.y} stroke="currentColor" stroke-opacity="0.08" stroke-width="1" />
            <text x="62" y={t.y + 4} text-anchor="end" class="fill-slate-400 text-[11px]">{t.label}</text>
          <% end %>

          <%= if @zero_y do %>
            <line x1="70" y1={@zero_y} x2="700" y2={@zero_y} stroke="currentColor" stroke-opacity="0.25" stroke-dasharray="3 3" stroke-width="1" />
          <% end %>

          <path d={@area_path} fill="url(#wanakaAreaFill)" />
          <path d={@line_path} fill="none" stroke="#059669" stroke-width="2.5" stroke-linejoin="round" stroke-linecap="round" class="dark:stroke-brand-500" />

          <%= for c <- @coords do %>
            <circle cx={c.x} cy={c.y} r="4.5" class="fill-brand-600 stroke-white stroke-2 dark:fill-brand-500 dark:stroke-slate-900">
              <title>{format_date(c.date)}: {format_money(c.value, @currency)}</title>
            </circle>
          <% end %>

          <%= for xl <- @x_labels do %>
            <text x={xl.x} y="228" text-anchor="middle" class="fill-slate-400 text-[11px]">{format_short_date(xl.date)}</text>
          <% end %>
        </svg>
      </div>
      """
    end
  end

  attr :bars, :list, required: true
  attr :currency, :string, default: "USD"
  attr :label, :string, default: "Daily spending"

  def bar_chart(assigns) do
    bars = assigns.bars
    width = 720.0
    height = 200.0
    pad_l = 64.0
    pad_r = 16.0
    pad_t = 16.0
    pad_b = 30.0
    plot_w = width - pad_l - pad_r
    plot_h = height - pad_t - pad_b

    max_v =
      bars
      |> Enum.map(&(&1.value * 1.0))
      |> Enum.max(fn -> 0.0 end)
      |> max(1.0)

    count = max(1, length(bars))
    slot_w = plot_w / count
    bar_w = max(4.0, slot_w - 4.0)

    rendered =
      bars
      |> Enum.with_index()
      |> Enum.map(fn {b, idx} ->
        h = b.value * 1.0 / max_v * plot_h
        x = Float.round(pad_l + idx * slot_w + (slot_w - bar_w) / 2.0, 1)
        y = Float.round(pad_t + plot_h - h, 1)
        %{x: x, y: y, w: Float.round(bar_w, 1), h: Float.round(max(h, 0.0), 1), day: b.day, label: b.label, value: b.value}
      end)

    ticks =
      for step <- 0..2 do
        v = step / 2.0 * max_v
        y = Float.round(pad_t + (1.0 - step / 2.0) * plot_h, 1)
        %{y: y, label: format_compact(v, assigns.currency)}
      end

    assigns =
      assigns
      |> assign(:rendered, rendered)
      |> assign(:ticks, ticks)

    ~H"""
    <div class="w-full overflow-hidden">
      <svg viewBox="0 0 720 200" class="h-48 w-full" role="img" aria-label={@label}>
        <%= for t <- @ticks do %>
          <line x1="64" y1={t.y} x2="704" y2={t.y} stroke="currentColor" stroke-opacity="0.08" stroke-width="1" />
          <text x="56" y={t.y + 4} text-anchor="end" class="fill-slate-400 text-[11px]">{t.label}</text>
        <% end %>

        <%= for b <- @rendered do %>
          <%= if b.h > 0 do %>
            <rect x={b.x} y={b.y} width={b.w} height={b.h} rx="3" class="fill-brand-600 opacity-90 transition-opacity hover:opacity-100 dark:fill-brand-500">
              <title>{b.label}: {format_money(b.value, @currency)}</title>
            </rect>
          <% end %>
          <%= if rem(b.day, 5) == 0 or b.day == 1 do %>
            <text x={b.x + b.w / 2.0} y="190" text-anchor="middle" class="fill-slate-400 text-[10px]">{b.day}</text>
          <% end %>
        <% end %>
      </svg>
    </div>
    """
  end
end
