defmodule PersonalFinancialWeb.HoldingsLive do
  @moduledoc """
  Assets (`/assets`) and Debts (`/debts`) LiveView:
  summary total converted to base currency, sorted list of holdings with native
  and base-converted hints, change badges, and investor-profile-gated Add modal.
  """
  use PersonalFinancialWeb, :live_view

  alias PersonalFinancial.{Events, Fx, Holdings, InvestorProfiles, Preferences}
  alias PersonalFinancialWeb.LiveAuth

  @impl true
  def mount(_params, _session, socket) do
    uid = socket.assigns.current_user.user_id
    if connected?(socket), do: Events.subscribe(uid)

    {:ok,
     socket
     |> assign(:show_modal, false)
     |> assign(:gate_error, false)
     |> assign(:modal_error, nil)
     |> assign(:form_category, "bank_account")}
  end

  @impl true
  def handle_info({:user_event, event}, socket)
      when event in [:holdings_changed, :preferences_changed, :investor_profile_changed] do
    uid = socket.assigns.current_user.user_id
    base_currency = Preferences.get_preferences(uid).baseCurrency

    {:noreply,
     socket
     |> assign(:base_currency, base_currency)
     |> load_holdings()}
  end

  def handle_info({:user_event, _}, socket), do: {:noreply, socket}

  @impl true
  def handle_params(_params, _uri, socket) do
    {kind, title, singular, path} =
      case socket.assigns.live_action do
        :debts -> {"liability", "Debts", "Debt", "/debts"}
        _ -> {"asset", "Assets", "Asset", "/assets"}
      end

    categories = Holdings.categories_for(kind)

    socket =
      socket
      |> assign(:kind, kind)
      |> assign(:section_title, title)
      |> assign(:singular, singular)
      |> assign(:current_path, path)
      |> assign(:page_title, "#{title} · Wanaka")
      |> assign(:categories, categories)
      |> assign(:form_category, hd(categories))
      |> assign(:show_modal, false)
      |> assign(:gate_error, false)
      |> assign(:modal_error, nil)
      |> load_holdings()

    {:noreply, socket}
  end

  @impl true
  def handle_event("open_add", _params, socket) do
    uid = socket.assigns.current_user.user_id

    case InvestorProfiles.check_standing(uid) do
      {:current, _} ->
        {:noreply,
         socket
         |> assign(:show_modal, true)
         |> assign(:gate_error, false)
         |> assign(:modal_error, nil)
         |> assign(:form_category, hd(socket.assigns.categories))}

      _ ->
        {:noreply,
         socket
         |> assign(:investor_standing, LiveAuth.compute_ui_standing(uid))
         |> assign(:gate_error, true)
         |> assign(:show_modal, false)}
    end
  end

  def handle_event("close_modal", _params, socket) do
    {:noreply, assign(socket, show_modal: false, gate_error: false, modal_error: nil)}
  end

  def handle_event("category_changed", %{"category" => cat}, socket) do
    {:noreply, assign(socket, :form_category, cat)}
  end

  def handle_event("save_holding", params, socket) do
    uid = socket.assigns.current_user.user_id

    case InvestorProfiles.check_standing(uid) do
      {:current, _} ->
        with {:ok, value_num} <- parse_required_number(params["value"], "Value"),
             {:ok, qty_num} <- parse_optional_quantity(params["category"], params["quantity"]) do
          payload =
            %{
              "kind" => socket.assigns.kind,
              "name" => params["name"] || "",
              "category" => params["category"] || hd(socket.assigns.categories),
              "currency" => params["currency"] || socket.assigns.base_currency,
              "value" => value_num,
              "valuedAt" => params["valued_at"] || Date.to_iso8601(Date.utc_today()),
              "notes" => blank_to_nil(params["notes"])
            }
            |> maybe_put_quantity(qty_num)

          case Holdings.create_asset(uid, payload) do
            {:ok, _created} ->
              {:noreply,
               socket
               |> assign(:show_modal, false)
               |> assign(:modal_error, nil)
               |> put_flash(:info, "#{socket.assigns.singular} added.")
               |> load_holdings()}

            {:error, :validation, fields} ->
              {:noreply, assign(socket, :modal_error, format_validation(fields))}

            {:error, :bad_request, msg} ->
              {:noreply, assign(socket, :modal_error, msg)}
          end
        else
          {:error, msg} ->
            {:noreply, assign(socket, :modal_error, msg)}
        end

      _ ->
        {:noreply,
         socket
         |> assign(:investor_standing, LiveAuth.compute_ui_standing(uid))
         |> assign(:show_modal, false)
         |> assign(:gate_error, true)}
    end
  end

  defp load_holdings(socket) do
    uid = socket.assigns.current_user.user_id
    kind = socket.assigns.kind
    base_currency = socket.assigns.base_currency

    raw_items = Holdings.list_assets(uid, kind)
    fx = Fx.Cache.get_fx_rates(base_currency)

    enriched =
      raw_items
      |> Enum.map(fn item ->
        val = to_float(item.currentValue)
        prev = if item.previousValue, do: to_float(item.previousValue), else: nil
        qty = if item.quantity, do: to_float(item.quantity), else: nil

        base_val =
          case Fx.Math.to_base(fx, item.currency) do
            nil -> nil
            factor -> Float.round(val * factor, 2)
          end

        delta = if prev, do: Float.round(val - prev, 2), else: nil

        delta_pct =
          if prev && prev > 0.0 do
            Float.round((val - prev) / prev * 100.0, 1)
          else
            nil
          end

        %{
          id: item.id,
          name: item.name,
          category: item.category,
          currency: item.currency,
          notes: item.notes,
          quantity: qty,
          current_value: val,
          current_date: item.currentValueDate,
          base_value: base_val,
          delta: delta,
          delta_pct: delta_pct
        }
      end)
      |> Enum.sort_by(fn it -> -(it.base_value || it.current_value) end)

    total_base =
      enriched
      |> Enum.reduce(0.0, fn it, acc -> acc + (it.base_value || 0.0) end)
      |> Float.round(2)

    missing_currencies =
      enriched
      |> Enum.filter(&is_nil(&1.base_value))
      |> Enum.map(& &1.currency)
      |> Enum.uniq()
      |> Enum.sort()

    socket
    |> assign(:items, enriched)
    |> assign(:total_base, total_base)
    |> assign(:missing_currencies, missing_currencies)
    |> assign(:investor_standing, LiveAuth.compute_ui_standing(uid))
  end

  defp parse_required_number(raw, label) when is_binary(raw) do
    case Float.parse(String.trim(raw)) do
      {num, ""} -> {:ok, num}
      _ -> {:error, "#{label} must be a valid number."}
    end
  end

  defp parse_required_number(_, label), do: {:error, "#{label} is required."}

  defp parse_optional_quantity("equity", raw) when is_binary(raw) do
    case String.trim(raw) do
      "" ->
        {:ok, nil}

      trimmed ->
        case Float.parse(trimmed) do
          {num, ""} -> {:ok, num}
          _ -> {:error, "Quantity must be a valid number."}
        end
    end
  end

  defp parse_optional_quantity(_, _), do: {:ok, nil}

  defp maybe_put_quantity(map, nil), do: map
  defp maybe_put_quantity(map, num), do: Map.put(map, "quantity", num)

  defp blank_to_nil(nil), do: nil

  defp blank_to_nil(s) when is_binary(s) do
    case String.trim(s) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp format_validation(fields) do
    fields
    |> Enum.map_join(" · ", fn {k, v} -> "#{k}: #{v}" end)
  end

  defp delta_tone(delta, "asset") when delta > 0, do: "bg-emerald-50 text-emerald-700 dark:bg-emerald-950/60 dark:text-emerald-300"
  defp delta_tone(delta, "asset") when delta < 0, do: "bg-rose-50 text-rose-700 dark:bg-rose-950/60 dark:text-rose-300"
  defp delta_tone(delta, "liability") when delta < 0, do: "bg-emerald-50 text-emerald-700 dark:bg-emerald-950/60 dark:text-emerald-300"
  defp delta_tone(delta, "liability") when delta > 0, do: "bg-rose-50 text-rose-700 dark:bg-rose-950/60 dark:text-rose-300"
  defp delta_tone(_, _), do: "bg-slate-100 text-slate-600 dark:bg-slate-800 dark:text-slate-300"

  defp format_qty(q) when is_float(q) do
    if q == Float.round(q, 0) do
      Integer.to_string(trunc(q))
    else
      :erlang.float_to_binary(q, [:compact, decimals: 6])
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="space-y-6">
      <div class="flex flex-wrap items-center justify-between gap-4">
        <div>
          <h1 class="text-2xl font-bold tracking-tight text-slate-900 dark:text-white">{@section_title}</h1>
          <p class="mt-0.5 text-sm text-slate-500 dark:text-slate-400">
            Total: <strong class="font-semibold text-slate-900 dark:text-white">{format_money(@total_base, @base_currency)}</strong>
            · {length(@items)} item(s)
          </p>
        </div>

        <button
          type="button"
          phx-click="open_add"
          class="inline-flex items-center gap-1.5 rounded-xl bg-brand-600 px-4 py-2.5 text-sm font-semibold text-white shadow-xs transition-colors hover:bg-brand-700"
        >
          + Add {@singular}
        </button>
      </div>

      <%= if @missing_currencies != [] do %>
        <div class="rounded-xl border border-amber-200 bg-amber-50 px-4 py-3 text-sm text-amber-900 dark:border-amber-900/60 dark:bg-amber-950/40 dark:text-amber-200">
          Missing exchange rates for: <strong>{Enum.join(@missing_currencies, ", ")}</strong>. Items in those currencies are excluded from the {@base_currency} total.
        </div>
      <% end %>

      <%= if @gate_error do %>
        <div class="rounded-2xl border border-amber-300 bg-amber-50 p-5 dark:border-amber-800 dark:bg-amber-950/50">
          <div class="flex flex-wrap items-center justify-between gap-4">
            <div>
              <h2 class="text-sm font-semibold text-amber-900 dark:text-amber-200">Investor profile required</h2>
              <p class="mt-1 text-sm text-amber-800 dark:text-amber-300">
                Complete or review your annual investor profile before adding new financial records.
              </p>
            </div>
            <div class="flex items-center gap-2">
              <.link
                navigate="/investor-profile?assess=1"
                class="rounded-xl bg-amber-600 px-4 py-2 text-xs font-semibold text-white hover:bg-amber-700"
              >
                Complete investor profile
              </.link>
              <button
                type="button"
                phx-click="close_modal"
                class="rounded-xl px-3 py-2 text-xs font-medium text-amber-800 hover:bg-amber-100 dark:text-amber-200 dark:hover:bg-amber-900/50"
              >
                Dismiss
              </button>
            </div>
          </div>
        </div>
      <% end %>

      <%= if @items == [] do %>
        <div class="rounded-2xl border border-dashed border-slate-300 bg-white p-10 text-center dark:border-slate-700 dark:bg-slate-900">
          <p class="text-sm text-slate-600 dark:text-slate-400">
            No {String.downcase(@section_title)} tracked yet.
          </p>
          <button
            type="button"
            phx-click="open_add"
            class="mt-4 rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white hover:bg-brand-700"
          >
            Add your first {String.downcase(@singular)}
          </button>
        </div>
      <% else %>
        <div class="divide-y divide-slate-200 overflow-hidden rounded-2xl border border-slate-200 bg-white shadow-xs dark:divide-slate-800 dark:border-slate-800 dark:bg-slate-900">
          <%= for item <- @items do %>
            <.link
              navigate={"#{@current_path}/#{item.id}"}
              class="flex flex-wrap items-center justify-between gap-4 px-5 py-4 transition-colors hover:bg-slate-50 dark:hover:bg-slate-800/50"
            >
              <div class="min-w-0">
                <div class="flex flex-wrap items-center gap-2">
                  <span class="truncate text-sm font-semibold text-slate-900 dark:text-white">{item.name}</span>
                  <span class="rounded-full bg-slate-100 px-2.5 py-0.5 text-xs font-medium text-slate-600 dark:bg-slate-800 dark:text-slate-300">
                    {category_label(item.category)}
                  </span>
                  <%= if item.quantity do %>
                    <span class="rounded-full bg-sky-50 px-2.5 py-0.5 text-xs font-medium text-sky-700 dark:bg-sky-950/60 dark:text-sky-300">
                      {format_qty(item.quantity)} shares
                    </span>
                  <% end %>
                </div>
                <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">
                  Valued {format_date(item.current_date)}
                  <%= if item.notes do %>
                    · {item.notes}
                  <% end %>
                </p>
              </div>

              <div class="flex items-center gap-3 text-right">
                <div>
                  <p class="text-base font-bold text-slate-900 dark:text-white">
                    {format_money(item.current_value, item.currency)}
                  </p>
                  <%= if item.currency != @base_currency and item.base_value do %>
                    <p class="text-xs text-slate-500 dark:text-slate-400">
                      ≈ {format_money(item.base_value, @base_currency)}
                    </p>
                  <% end %>
                </div>

                <%= if item.delta do %>
                  <span class={[
                    "rounded-lg px-2 py-1 text-xs font-semibold",
                    delta_tone(item.delta, @kind)
                  ]}>
                    {if item.delta > 0, do: "+", else: ""}{format_money(item.delta, item.currency)}
                    <%= if item.delta_pct do %>
                      ({if item.delta_pct > 0, do: "+", else: ""}{item.delta_pct}%)
                    <% end %>
                  </span>
                <% end %>

                <span class="text-slate-300 dark:text-slate-600">→</span>
              </div>
            </.link>
          <% end %>
        </div>
      <% end %>

      <%= if @show_modal do %>
        <div class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4 backdrop-blur-xs">
          <div class="w-full max-w-lg rounded-2xl border border-slate-200 bg-white p-6 shadow-xl dark:border-slate-800 dark:bg-slate-900">
            <div class="flex items-center justify-between">
              <h2 class="text-lg font-semibold text-slate-900 dark:text-white">Add {@singular}</h2>
              <button
                type="button"
                phx-click="close_modal"
                class="rounded-lg px-2 py-1 text-sm text-slate-400 hover:bg-slate-100 hover:text-slate-700 dark:hover:bg-slate-800"
              >
                ✕
              </button>
            </div>

            <%= if @modal_error do %>
              <div class="mt-4 rounded-xl border border-rose-200 bg-rose-50 px-3.5 py-2.5 text-sm text-rose-800 dark:border-rose-900/60 dark:bg-rose-950/40 dark:text-rose-200">
                {@modal_error}
              </div>
            <% end %>

            <form phx-submit="save_holding" class="mt-5 space-y-4">
              <div>
                <label for="holding_name" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Name</label>
                <input
                  id="holding_name"
                  name="name"
                  type="text"
                  required
                  maxlength="80"
                  placeholder={if @kind == "asset", do: "e.g. Checking account, Vanguard S&P 500", else: "e.g. Home mortgage, Auto loan"}
                  class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                />
              </div>

              <div class="grid gap-4 sm:grid-cols-2">
                <div>
                  <label for="holding_category" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Category</label>
                  <select
                    id="holding_category"
                    name="category"
                    phx-change="category_changed"
                    class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                  >
                    <%= for cat <- @categories do %>
                      <option value={cat} selected={cat == @form_category}>{category_label(cat)}</option>
                    <% end %>
                  </select>
                </div>

                <div>
                  <label for="holding_currency" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Currency</label>
                  <select
                    id="holding_currency"
                    name="currency"
                    class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                  >
                    <%= for curr <- supported_currencies() do %>
                      <option value={curr} selected={curr == @base_currency}>{curr}</option>
                    <% end %>
                  </select>
                </div>
              </div>

              <div class="grid gap-4 sm:grid-cols-2">
                <div>
                  <label for="holding_value" class="block text-sm font-medium text-slate-700 dark:text-slate-300">
                    {if @kind == "asset", do: "Current value", else: "Amount owed"}
                  </label>
                  <input
                    id="holding_value"
                    name="value"
                    type="number"
                    step="0.01"
                    min="0"
                    required
                    placeholder="0.00"
                    class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                  />
                </div>

                <div>
                  <label for="holding_valued_at" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Date</label>
                  <input
                    id="holding_valued_at"
                    name="valued_at"
                    type="date"
                    required
                    value={Date.to_iso8601(Date.utc_today())}
                    class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                  />
                </div>
              </div>

              <%= if @form_category == "equity" do %>
                <div>
                  <label for="holding_quantity" class="block text-sm font-medium text-slate-700 dark:text-slate-300">
                    Shares / units <span class="text-xs font-normal text-slate-400">(optional)</span>
                  </label>
                  <input
                    id="holding_quantity"
                    name="quantity"
                    type="number"
                    step="any"
                    min="0"
                    placeholder="e.g. 12.5"
                    class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                  />
                </div>
              <% end %>

              <div>
                <label for="holding_notes" class="block text-sm font-medium text-slate-700 dark:text-slate-300">
                  Notes <span class="text-xs font-normal text-slate-400">(optional)</span>
                </label>
                <textarea
                  id="holding_notes"
                  name="notes"
                  rows="2"
                  maxlength="500"
                  class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                ></textarea>
              </div>

              <div class="flex justify-end gap-2 pt-2">
                <button
                  type="button"
                  phx-click="close_modal"
                  class="rounded-xl border border-slate-300 px-4 py-2 text-sm font-medium text-slate-700 hover:bg-slate-50 dark:border-slate-700 dark:text-slate-200 dark:hover:bg-slate-800"
                >
                  Cancel
                </button>
                <button
                  type="submit"
                  class="rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white hover:bg-brand-700"
                >
                  Save {@singular}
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
