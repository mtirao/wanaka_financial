defmodule PersonalFinancialWeb.ExpensesLive do
  @moduledoc """
  Expenses LiveView (`/expenses`, optional `?month=YYYY-MM`):
  month navigation, KPI cards (monthly spend, vs previous month, daily average,
  top category), SVG daily spending bar chart, category breakdown, transactions
  grouped by day, and investor-profile-gated Add/Edit modal with emoji category picker.
  """
  use PersonalFinancialWeb, :live_view

  alias PersonalFinancial.{Events, Expenses, Fx, InvestorProfiles, Preferences}
  alias PersonalFinancialWeb.LiveAuth

  @impl true
  def mount(_params, _session, socket) do
    uid = socket.assigns.current_user.user_id
    if connected?(socket), do: Events.subscribe(uid)

    {:ok,
     socket
     |> assign(:page_title, "Expenses · Wanaka")
     |> assign(:current_path, "/expenses")
     |> assign(:modal, nil)
     |> assign(:editing_expense, nil)
     |> assign(:selected_category, "groceries")
     |> assign(:modal_error, nil)
     |> assign(:gate_error, false)}
  end

  @impl true
  def handle_info({:user_event, event}, socket)
      when event in [:expenses_changed, :preferences_changed, :investor_profile_changed] do
    uid = socket.assigns.current_user.user_id
    base_currency = Preferences.get_preferences(uid).baseCurrency

    {:noreply,
     socket
     |> assign(:base_currency, base_currency)
     |> load_month_expenses(Date.utc_today())}
  end

  def handle_info({:user_event, _}, socket), do: {:noreply, socket}

  @impl true
  def handle_params(params, _uri, socket) do
    today = Date.utc_today()
    current_ym = Calendar.strftime(today, "%Y-%m")
    month = clamp_month(params["month"], current_ym)

    socket =
      socket
      |> assign(:month, month)
      |> assign(:current_ym, current_ym)
      |> assign(:prev_month, shift_month(month, -1))
      |> assign(:next_month, if(month < current_ym, do: shift_month(month, 1), else: nil))
      |> load_month_expenses(today)

    {:noreply, socket}
  end

  @impl true
  def handle_event("open_add", _params, socket) do
    with_standing(socket, fn s ->
      assign(s,
        modal: :add,
        editing_expense: nil,
        selected_category: "groceries",
        modal_error: nil,
        gate_error: false
      )
    end)
  end

  def handle_event("open_edit", %{"id" => id}, socket) do
    with_standing(socket, fn s ->
      case Enum.find(s.assigns.month_expenses, &(&1.id == id)) do
        nil ->
          put_flash(s, :error, "Expense not found.")

        exp ->
          assign(s,
            modal: :edit,
            editing_expense: exp,
            selected_category: exp.category,
            modal_error: nil,
            gate_error: false
          )
      end
    end)
  end

  def handle_event("pick_category", %{"category" => cat}, socket) do
    {:noreply, assign(socket, :selected_category, cat)}
  end

  def handle_event("close_modal", _params, socket) do
    {:noreply, assign(socket, modal: nil, editing_expense: nil, modal_error: nil, gate_error: false)}
  end

  def handle_event("save_expense", params, socket) do
    with_standing(socket, fn s ->
      uid = s.assigns.current_user.user_id

      case parse_amount(params["amount"]) do
        {:ok, amount_num} ->
          payload = %{
            "date" => params["date"] || Date.to_iso8601(Date.utc_today()),
            "spentTime" => blank_to_nil(params["spent_time"]),
            "amount" => amount_num,
            "currency" => params["currency"] || s.assigns.base_currency,
            "category" => s.assigns.selected_category,
            "description" => blank_to_nil(params["description"])
          }

          result =
            case s.assigns.modal do
              :edit -> Expenses.update_expense(uid, s.assigns.editing_expense.id, payload)
              _ -> Expenses.create_expense(uid, payload)
            end

          case result do
            {:ok, _} ->
              msg = if s.assigns.modal == :edit, do: "Expense updated.", else: "Expense recorded."

              s
              |> assign(modal: nil, editing_expense: nil, modal_error: nil)
              |> put_flash(:info, msg)
              |> load_month_expenses(Date.utc_today())

            {:error, :validation, fields} ->
              assign(s, :modal_error, Enum.map_join(fields, " · ", fn {k, v} -> "#{k}: #{v}" end))

            {:error, :bad_request, msg} ->
              assign(s, :modal_error, msg)

            {:error, _, _, msg} ->
              assign(s, :modal_error, msg)
          end

        {:error, msg} ->
          assign(s, :modal_error, msg)
      end
    end)
  end

  def handle_event("delete_expense", %{"id" => id}, socket) do
    uid = socket.assigns.current_user.user_id

    case Expenses.delete_expense(uid, id) do
      :ok ->
        {:noreply,
         socket
         |> put_flash(:info, "Expense deleted.")
         |> load_month_expenses(Date.utc_today())}

      {:error, _, _, msg} ->
        {:noreply, put_flash(socket, :error, msg)}
    end
  end

  defp with_standing(socket, fun) do
    uid = socket.assigns.current_user.user_id

    case InvestorProfiles.check_standing(uid) do
      {:current, _} ->
        {:noreply, fun.(socket)}

      _ ->
        {:noreply,
         socket
         |> assign(:investor_standing, LiveAuth.compute_ui_standing(uid))
         |> assign(:modal, nil)
         |> assign(:gate_error, true)}
    end
  end

  defp load_month_expenses(socket, today) do
    uid = socket.assigns.current_user.user_id
    month = socket.assigns.month
    prev_ym = socket.assigns.prev_month
    base_currency = socket.assigns.base_currency

    {:ok, month_start} = Date.from_iso8601("#{month}-01")
    days_in_month = Date.days_in_month(month_start)
    month_end = %{month_start | day: days_in_month}
    {:ok, prev_start} = Date.from_iso8601("#{prev_ym}-01")

    all_rows = Expenses.list_expenses(uid, prev_start, month_end)
    fx = Fx.Cache.get_fx_rates(base_currency)

    {curr_raw, prev_raw} =
      Enum.split_with(all_rows, fn e -> String.starts_with?(e.date, month) end)

    curr_items = Enum.map(curr_raw, &enrich_expense(&1, fx))
    prev_items = Enum.map(prev_raw, &enrich_expense(&1, fx))

    is_current_month = month == socket.assigns.current_ym
    days_elapsed = if is_current_month, do: max(1, today.day), else: days_in_month

    prev_cutoff_day = min(days_elapsed, Date.days_in_month(prev_start))
    prev_cutoff_iso = Date.to_iso8601(%{prev_start | day: prev_cutoff_day})

    month_total =
      curr_items
      |> Enum.reduce(0.0, fn e, acc -> acc + (e.base_amount || 0.0) end)
      |> Float.round(2)

    prev_total =
      prev_items
      |> Enum.filter(fn e -> not is_current_month or e.date <= prev_cutoff_iso end)
      |> Enum.reduce(0.0, fn e, acc -> acc + (e.base_amount || 0.0) end)
      |> Float.round(2)

    delta_pct =
      if prev_total > 0.0 do
        Float.round((month_total - prev_total) / prev_total * 100.0, 1)
      else
        nil
      end

    daily_avg = Float.round(month_total / days_elapsed, 2)

    by_day =
      Enum.reduce(curr_items, %{}, fn e, acc ->
        day_num = e.date |> String.slice(8, 2) |> String.to_integer()
        Map.update(acc, day_num, e.base_amount || 0.0, &(&1 + (e.base_amount || 0.0)))
      end)

    daily_bars =
      for day <- 1..days_in_month do
        day_str = String.pad_leading(Integer.to_string(day), 2, "0")
        %{day: day, label: format_short_date("#{month}-#{day_str}"), value: Float.round(Map.get(by_day, day, 0.0), 2)}
      end

    category_breakdown =
      curr_items
      |> Enum.group_by(& &1.category)
      |> Enum.map(fn {cat, list} ->
        total = list |> Enum.reduce(0.0, &(&2 + (&1.base_amount || 0.0))) |> Float.round(2)
        %{category: cat, count: length(list), total: total}
      end)
      |> Enum.sort_by(&(-&1.total))

    top_category = List.first(category_breakdown)

    grouped_days =
      curr_items
      |> Enum.group_by(& &1.date)
      |> Enum.sort_by(fn {d, _} -> d end, :desc)
      |> Enum.map(fn {d, items} ->
        day_sum = items |> Enum.reduce(0.0, &(&2 + (&1.base_amount || 0.0))) |> Float.round(2)
        {d, day_sum, items}
      end)

    missing_currencies =
      curr_items
      |> Enum.filter(&is_nil(&1.base_amount))
      |> Enum.map(& &1.currency)
      |> Enum.uniq()
      |> Enum.sort()

    socket
    |> assign(:month_expenses, curr_items)
    |> assign(:month_total, month_total)
    |> assign(:prev_total, prev_total)
    |> assign(:delta_pct, delta_pct)
    |> assign(:daily_avg, daily_avg)
    |> assign(:daily_bars, daily_bars)
    |> assign(:category_breakdown, category_breakdown)
    |> assign(:top_category, top_category)
    |> assign(:grouped_days, grouped_days)
    |> assign(:missing_currencies, missing_currencies)
    |> assign(:is_current_month, is_current_month)
    |> assign(:investor_standing, LiveAuth.compute_ui_standing(uid))
  end

  defp enrich_expense(e, fx) do
    amt = to_float(e.amount)

    base_amt =
      case Fx.Math.to_base(fx, e.currency) do
        nil -> nil
        factor -> Float.round(amt * factor, 2)
      end

    Map.merge(e, %{amount_float: amt, base_amount: base_amt})
  end

  defp clamp_month(nil, current_ym), do: current_ym

  defp clamp_month(raw, current_ym) when is_binary(raw) do
    if Regex.match?(~r/^\d{4}-(0[1-9]|1[0-2])$/, raw) and raw <= current_ym do
      raw
    else
      current_ym
    end
  end

  defp shift_month(ym, delta_months) do
    [y_str, m_str] = String.split(ym, "-")
    total = String.to_integer(y_str) * 12 + (String.to_integer(m_str) - 1) + delta_months
    y = div(total, 12)
    m = rem(total, 12) + 1
    "#{y}-#{String.pad_leading(Integer.to_string(m), 2, "0")}"
  end

  defp parse_amount(raw) when is_binary(raw) do
    case Float.parse(String.trim(raw)) do
      {num, ""} when num > 0 -> {:ok, num}
      _ -> {:error, "Amount must be a positive number."}
    end
  end

  defp parse_amount(_), do: {:error, "Amount is required."}

  defp blank_to_nil(nil), do: nil

  defp blank_to_nil(s) when is_binary(s) do
    case String.trim(s) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp default_modal_date(month, current_ym) do
    if month == current_ym do
      Date.to_iso8601(Date.utc_today())
    else
      "#{month}-01"
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="space-y-6">
      <div class="flex flex-wrap items-center justify-between gap-4">
        <div>
          <h1 class="text-2xl font-bold tracking-tight text-slate-900 dark:text-white">Expenses</h1>
          <p class="mt-0.5 text-sm text-slate-500 dark:text-slate-400">
            Track daily spending in {@base_currency}
          </p>
        </div>

        <div class="flex flex-wrap items-center gap-3">
          <div class="inline-flex items-center rounded-xl border border-slate-200 bg-white p-1 shadow-xs dark:border-slate-800 dark:bg-slate-900">
            <.link
              patch={"/expenses?month=#{@prev_month}"}
              class="rounded-lg px-2.5 py-1 text-sm font-medium text-slate-600 hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-800"
              aria-label="Previous month"
            >
              ←
            </.link>
            <span class="min-w-32 px-3 text-center text-sm font-semibold text-slate-900 dark:text-white">
              {format_month_label(@month)}
            </span>
            <%= if @next_month do %>
              <.link
                patch={"/expenses?month=#{@next_month}"}
                class="rounded-lg px-2.5 py-1 text-sm font-medium text-slate-600 hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-800"
                aria-label="Next month"
              >
                →
              </.link>
            <% else %>
              <span class="rounded-lg px-2.5 py-1 text-sm text-slate-300 dark:text-slate-700">→</span>
            <% end %>
          </div>

          <button
            type="button"
            phx-click="open_add"
            class="rounded-xl bg-brand-600 px-4 py-2.5 text-sm font-semibold text-white shadow-xs hover:bg-brand-700"
          >
            + Add expense
          </button>
        </div>
      </div>

      <%= if @missing_currencies != [] do %>
        <div class="rounded-xl border border-amber-200 bg-amber-50 px-4 py-3 text-sm text-amber-900 dark:border-amber-900/60 dark:bg-amber-950/40 dark:text-amber-200">
          Missing exchange rates for: <strong>{Enum.join(@missing_currencies, ", ")}</strong>. Those expenses are excluded from {@base_currency} totals.
        </div>
      <% end %>

      <%= if @gate_error do %>
        <div class="rounded-2xl border border-amber-300 bg-amber-50 p-5 dark:border-amber-800 dark:bg-amber-950/50">
          <div class="flex flex-wrap items-center justify-between gap-4">
            <p class="text-sm text-amber-900 dark:text-amber-200">
              Complete or review your annual investor profile before recording or editing expenses.
            </p>
            <div class="flex items-center gap-2">
              <.link navigate="/investor-profile?assess=1" class="rounded-xl bg-amber-600 px-4 py-2 text-xs font-semibold text-white hover:bg-amber-700">
                Complete investor profile
              </.link>
              <button type="button" phx-click="close_modal" class="rounded-xl px-3 py-2 text-xs font-medium text-amber-800 dark:text-amber-200">
                Dismiss
              </button>
            </div>
          </div>
        </div>
      <% end %>

      <!-- KPI summary cards -->
      <div class="grid gap-4 sm:grid-cols-3">
        <div class="rounded-2xl border border-slate-200 bg-white p-5 shadow-xs dark:border-slate-800 dark:bg-slate-900">
          <p class="text-xs font-semibold uppercase tracking-wider text-slate-400">Spent in {format_month_label(@month)}</p>
          <p class="mt-2 text-2xl font-bold text-slate-900 dark:text-white">
            {format_money(@month_total, @base_currency)}
          </p>
          <%= if @delta_pct do %>
            <p class={[
              "mt-1 text-xs font-medium",
              @delta_pct <= 0 && "text-emerald-600 dark:text-emerald-400",
              @delta_pct > 0 && "text-rose-600 dark:text-rose-400"
            ]}>
              {if @delta_pct > 0, do: "+", else: ""}{@delta_pct}% vs {format_month_label(@prev_month)}
              {if @is_current_month, do: "(same pace)", else: ""}
            </p>
          <% else %>
            <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">{length(@month_expenses)} expense(s)</p>
          <% end %>
        </div>

        <div class="rounded-2xl border border-slate-200 bg-white p-5 shadow-xs dark:border-slate-800 dark:bg-slate-900">
          <p class="text-xs font-semibold uppercase tracking-wider text-slate-400">Daily average</p>
          <p class="mt-2 text-2xl font-bold text-slate-900 dark:text-white">
            {format_money(@daily_avg, @base_currency)}
          </p>
          <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">per day</p>
        </div>

        <div class="rounded-2xl border border-slate-200 bg-white p-5 shadow-xs dark:border-slate-800 dark:bg-slate-900">
          <p class="text-xs font-semibold uppercase tracking-wider text-slate-400">Top category</p>
          <%= if @top_category do %>
            <p class="mt-2 text-xl font-bold text-slate-900 dark:text-white">
              {category_emoji(@top_category.category)} {category_label(@top_category.category)}
            </p>
            <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">
              {format_money(@top_category.total, @base_currency)} ({@top_category.count})
            </p>
          <% else %>
            <p class="mt-2 text-xl font-bold text-slate-400">—</p>
          <% end %>
        </div>
      </div>

      <!-- Daily spending bar chart -->
      <div class="rounded-2xl border border-slate-200 bg-white p-6 shadow-xs dark:border-slate-800 dark:bg-slate-900">
        <h2 class="text-base font-semibold text-slate-900 dark:text-white">Daily spending</h2>
        <div class="mt-4">
          <.bar_chart bars={@daily_bars} currency={@base_currency} label="Daily spending" />
        </div>
      </div>

      <!-- Category breakdown + grouped transactions -->
      <div class="grid gap-6 lg:grid-cols-3">
        <div class="rounded-2xl border border-slate-200 bg-white p-6 shadow-xs dark:border-slate-800 dark:bg-slate-900">
          <h2 class="text-base font-semibold text-slate-900 dark:text-white">By category</h2>
          <%= if @category_breakdown == [] do %>
            <p class="mt-4 text-sm text-slate-400">No spending in this month.</p>
          <% else %>
            <% max_cat = @category_breakdown |> Enum.map(& &1.total) |> Enum.max() |> max(1.0) %>
            <div class="mt-4 space-y-3">
              <%= for row <- @category_breakdown do %>
                <% pct = min(100, round(row.total / max_cat * 100)) %>
                <div>
                  <div class="flex items-center justify-between text-sm">
                    <span class="font-medium text-slate-700 dark:text-slate-200">
                      {category_emoji(row.category)} {category_label(row.category)}
                    </span>
                    <span class="font-semibold text-slate-900 dark:text-white">
                      {format_money(row.total, @base_currency)}
                    </span>
                  </div>
                  <div class="mt-1 h-1.5 w-full overflow-hidden rounded-full bg-slate-100 dark:bg-slate-800">
                    <div class="h-full rounded-full bg-brand-500" style={"width: #{pct}%"}></div>
                  </div>
                </div>
              <% end %>
            </div>
          <% end %>
        </div>

        <div class="space-y-4 lg:col-span-2">
          <%= if @grouped_days == [] do %>
            <div class="rounded-2xl border border-dashed border-slate-300 bg-white p-10 text-center dark:border-slate-700 dark:bg-slate-900">
              <p class="text-sm text-slate-500 dark:text-slate-400">
                No expenses recorded for {format_month_label(@month)}.
              </p>
              <button
                type="button"
                phx-click="open_add"
                class="mt-4 rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white hover:bg-brand-700"
              >
                Add an expense
              </button>
            </div>
          <% else %>
            <%= for {day_iso, day_sum, items} <- @grouped_days do %>
              <div class="overflow-hidden rounded-2xl border border-slate-200 bg-white shadow-xs dark:border-slate-800 dark:bg-slate-900">
                <div class="flex items-center justify-between border-b border-slate-100 bg-slate-50/70 px-5 py-2.5 text-xs font-semibold text-slate-500 dark:border-slate-800 dark:bg-slate-950/40 dark:text-slate-400">
                  <span>{format_date(day_iso)}</span>
                  <span>{format_money(day_sum, @base_currency)}</span>
                </div>
                <div class="divide-y divide-slate-100 dark:divide-slate-800">
                  <%= for exp <- items do %>
                    <div class="flex flex-wrap items-center justify-between gap-3 px-5 py-3.5">
                      <div class="flex min-w-0 items-center gap-3">
                        <span class="flex size-9 shrink-0 items-center justify-center rounded-xl bg-slate-100 text-lg dark:bg-slate-800">
                          {category_emoji(exp.category)}
                        </span>
                        <div class="min-w-0">
                          <p class="truncate text-sm font-medium text-slate-900 dark:text-white">
                            {exp.description || category_label(exp.category)}
                          </p>
                          <p class="text-xs text-slate-500 dark:text-slate-400">
                            {category_label(exp.category)}
                            <%= if exp.spentTime do %>
                              · {exp.spentTime}
                            <% end %>
                            <%= if exp.shoppingListId do %>
                              · <.link navigate={"/shopping/#{exp.shoppingListId}"} class="text-brand-600 hover:underline dark:text-brand-400">Shopping trip</.link>
                            <% end %>
                          </p>
                        </div>
                      </div>

                      <div class="flex items-center gap-3">
                        <div class="text-right">
                          <p class="text-sm font-semibold text-slate-900 dark:text-white">
                            {format_money(exp.amount_float, exp.currency)}
                          </p>
                          <%= if exp.currency != @base_currency and exp.base_amount do %>
                            <p class="text-[11px] text-slate-400">
                              ≈ {format_money(exp.base_amount, @base_currency)}
                            </p>
                          <% end %>
                        </div>

                        <button
                          type="button"
                          phx-click="open_edit"
                          phx-value-id={exp.id}
                          class="rounded-lg px-2 py-1 text-xs font-medium text-slate-500 hover:bg-slate-100 hover:text-slate-900 dark:text-slate-400 dark:hover:bg-slate-800"
                        >
                          Edit
                        </button>
                        <button
                          type="button"
                          phx-click="delete_expense"
                          phx-value-id={exp.id}
                          data-confirm="Delete this expense?"
                          class="rounded-lg px-2 py-1 text-xs font-medium text-rose-600 hover:bg-rose-50 dark:text-rose-400 dark:hover:bg-rose-950/40"
                        >
                          Delete
                        </button>
                      </div>
                    </div>
                  <% end %>
                </div>
              </div>
            <% end %>
          <% end %>
        </div>
      </div>

      <!-- Add / Edit Expense Modal -->
      <%= if @modal in [:add, :edit] do %>
        <div class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4 backdrop-blur-xs">
          <div class="max-h-[90vh] w-full max-w-lg overflow-y-auto rounded-2xl border border-slate-200 bg-white p-6 shadow-xl dark:border-slate-800 dark:bg-slate-900">
            <div class="flex items-center justify-between">
              <h2 class="text-lg font-semibold text-slate-900 dark:text-white">
                {if @modal == :add, do: "Add expense", else: "Edit expense"}
              </h2>
              <button type="button" phx-click="close_modal" class="rounded-lg px-2 py-1 text-sm text-slate-400 hover:bg-slate-100 dark:hover:bg-slate-800">
                ✕
              </button>
            </div>

            <%= if @modal_error do %>
              <div class="mt-4 rounded-xl border border-rose-200 bg-rose-50 px-3.5 py-2.5 text-sm text-rose-800 dark:border-rose-900/60 dark:bg-rose-950/40 dark:text-rose-200">
                {@modal_error}
              </div>
            <% end %>

            <div class="mt-4">
              <p class="text-sm font-medium text-slate-700 dark:text-slate-300">Category</p>
              <div class="mt-2 grid grid-cols-3 gap-2 sm:grid-cols-4">
                <%= for cat <- Expenses.categories() do %>
                  <button
                    type="button"
                    phx-click="pick_category"
                    phx-value-category={cat}
                    class={[
                      "flex flex-col items-center rounded-xl border px-2 py-2 text-xs font-medium transition-colors",
                      @selected_category == cat &&
                        "border-brand-500 bg-brand-50 text-brand-700 dark:bg-brand-500/15 dark:text-brand-300",
                      @selected_category != cat &&
                        "border-slate-200 text-slate-600 hover:bg-slate-50 dark:border-slate-800 dark:text-slate-300 dark:hover:bg-slate-800"
                    ]}
                  >
                    <span class="text-base">{category_emoji(cat)}</span>
                    <span class="mt-1 truncate">{category_label(cat)}</span>
                  </button>
                <% end %>
              </div>
            </div>

            <form phx-submit="save_expense" class="mt-5 space-y-4">
              <div class="grid gap-4 sm:grid-cols-2">
                <div>
                  <label for="exp_amount" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Amount</label>
                  <input
                    id="exp_amount"
                    name="amount"
                    type="number"
                    step="0.01"
                    min="0.01"
                    required
                    value={if @editing_expense, do: :erlang.float_to_binary(@editing_expense.amount_float, decimals: 2), else: ""}
                    placeholder="0.00"
                    class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                  />
                </div>

                <div>
                  <label for="exp_currency" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Currency</label>
                  <select
                    id="exp_currency"
                    name="currency"
                    class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                  >
                    <%= for curr <- supported_currencies() do %>
                      <option value={curr} selected={curr == (if @editing_expense, do: @editing_expense.currency, else: @base_currency)}>
                        {curr}
                      </option>
                    <% end %>
                  </select>
                </div>
              </div>

              <div class="grid gap-4 sm:grid-cols-2">
                <div>
                  <label for="exp_date" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Date</label>
                  <input
                    id="exp_date"
                    name="date"
                    type="date"
                    required
                    value={if @editing_expense, do: @editing_expense.date, else: default_modal_date(@month, @current_ym)}
                    class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                  />
                </div>

                <div>
                  <label for="exp_time" class="block text-sm font-medium text-slate-700 dark:text-slate-300">
                    Time <span class="text-xs font-normal text-slate-400">(optional)</span>
                  </label>
                  <input
                    id="exp_time"
                    name="spent_time"
                    type="time"
                    value={if @editing_expense, do: @editing_expense.spentTime || "", else: ""}
                    class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                  />
                </div>
              </div>

              <div>
                <label for="exp_description" class="block text-sm font-medium text-slate-700 dark:text-slate-300">
                  Description <span class="text-xs font-normal text-slate-400">(optional)</span>
                </label>
                <input
                  id="exp_description"
                  name="description"
                  type="text"
                  maxlength="120"
                  value={if @editing_expense, do: @editing_expense.description || "", else: ""}
                  placeholder="e.g. Trader Joe's groceries"
                  class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                />
              </div>

              <div class="flex justify-end gap-2 pt-2">
                <button type="button" phx-click="close_modal" class="rounded-xl border border-slate-300 px-4 py-2 text-sm font-medium text-slate-700 dark:border-slate-700 dark:text-slate-200">
                  Cancel
                </button>
                <button type="submit" class="rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white hover:bg-brand-700">
                  {if @modal == :add, do: "Save expense", else: "Update expense"}
                </button>
              </div>
            </form>
          </div>
        </div>
      <% end %>
    </div>
    """
  end
end
