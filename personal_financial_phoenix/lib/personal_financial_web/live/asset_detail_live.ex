defmodule PersonalFinancialWeb.AssetDetailLive do
  @moduledoc """
  Holding detail LiveView (`/assets/:id` and `/debts/:id`):
  current valuation summary, valuation history SVG line chart, valuation CRUD
  (preserving the `409 LAST_VALUATION` invariant), and holding metadata edit/delete.
  """
  use PersonalFinancialWeb, :live_view

  alias PersonalFinancial.{Events, Fx, Holdings, InvestorProfiles, Preferences, Validation}
  alias PersonalFinancialWeb.LiveAuth

  @impl true
  def mount(_params, _session, socket) do
    uid = socket.assigns.current_user.user_id
    if connected?(socket), do: Events.subscribe(uid)

    {:ok,
     socket
     |> assign(:modal, nil)
     |> assign(:editing_val, nil)
     |> assign(:modal_error, nil)
     |> assign(:gate_error, false)
     |> assign(:edit_category, nil)}
  end

  @impl true
  def handle_info({:user_event, event}, socket)
      when event in [:holdings_changed, :preferences_changed, :investor_profile_changed] do
    uid = socket.assigns.current_user.user_id
    base_currency = Preferences.get_preferences(uid).baseCurrency
    socket = assign(socket, :base_currency, base_currency)

    case load_detail(socket, socket.assigns.asset.id) do
      {:ok, reloaded} -> {:noreply, reloaded}
      :not_found -> {:noreply, push_navigate(socket, to: socket.assigns.list_path)}
    end
  end

  def handle_info({:user_event, _}, socket), do: {:noreply, socket}

  @impl true
  def handle_params(%{"id" => raw_id}, _uri, socket) do
    {list_path, section_label} =
      case socket.assigns.live_action do
        :debts -> {"/debts", "Debts"}
        _ -> {"/assets", "Assets"}
      end

    socket =
      socket
      |> assign(:list_path, list_path)
      |> assign(:section_label, section_label)
      |> assign(:current_path, list_path)

    case Validation.parse_uuid(raw_id) do
      {:ok, asset_id} ->
        case load_detail(socket, asset_id) do
          {:ok, loaded_socket} ->
            {:noreply, loaded_socket}

          :not_found ->
            {:noreply,
             socket
             |> put_flash(:error, "Holding not found.")
             |> push_navigate(to: list_path)}
        end

      _ ->
        {:noreply,
         socket
         |> put_flash(:error, "Invalid holding id.")
         |> push_navigate(to: list_path)}
    end
  end

  @impl true
  def handle_event("open_add_val", _params, socket) do
    with_standing(socket, fn s ->
      assign(s, modal: :add_val, editing_val: nil, modal_error: nil, gate_error: false)
    end)
  end

  def handle_event("open_edit_val", %{"id" => val_id}, socket) do
    with_standing(socket, fn s ->
      case Enum.find(s.assigns.valuations, &(&1.id == val_id)) do
        nil -> put_flash(s, :error, "Valuation not found.")
        val -> assign(s, modal: :edit_val, editing_val: val, modal_error: nil, gate_error: false)
      end
    end)
  end

  def handle_event("open_edit_holding", _params, socket) do
    with_standing(socket, fn s ->
      assign(s,
        modal: :edit_holding,
        edit_category: s.assigns.asset.category,
        modal_error: nil,
        gate_error: false
      )
    end)
  end

  def handle_event("edit_category_changed", %{"category" => cat}, socket) do
    {:noreply, assign(socket, :edit_category, cat)}
  end

  def handle_event("close_modal", _params, socket) do
    {:noreply, assign(socket, modal: nil, editing_val: nil, modal_error: nil, gate_error: false)}
  end

  def handle_event("save_add_val", params, socket) do
    with_standing(socket, fn s ->
      uid = s.assigns.current_user.user_id
      asset_id = s.assigns.asset.id

      case parse_number(params["value"], "Value") do
        {:ok, num} ->
          payload = %{
            "value" => num,
            "valuedAt" => params["valued_at"] || Date.to_iso8601(Date.utc_today()),
            "note" => blank_to_nil(params["note"])
          }

          case Holdings.create_valuation(uid, asset_id, payload) do
            {:ok, _} ->
              {:ok, reloaded} = load_detail(s, asset_id)

              reloaded
              |> assign(modal: nil, modal_error: nil)
              |> put_flash(:info, "Valuation added.")

            {:error, :validation, fields} ->
              assign(s, :modal_error, format_validation(fields))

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

  def handle_event("save_edit_val", params, socket) do
    with_standing(socket, fn s ->
      uid = s.assigns.current_user.user_id
      asset_id = s.assigns.asset.id
      val_id = s.assigns.editing_val.id

      case parse_number(params["value"], "Value") do
        {:ok, num} ->
          payload = %{
            "value" => num,
            "valuedAt" => params["valued_at"] || s.assigns.editing_val.valuedAt,
            "note" => blank_to_nil(params["note"])
          }

          case Holdings.update_valuation(uid, asset_id, val_id, payload) do
            {:ok, _} ->
              {:ok, reloaded} = load_detail(s, asset_id)

              reloaded
              |> assign(modal: nil, editing_val: nil, modal_error: nil)
              |> put_flash(:info, "Valuation updated.")

            {:error, :validation, fields} ->
              assign(s, :modal_error, format_validation(fields))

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

  def handle_event("delete_val", %{"id" => val_id}, socket) do
    uid = socket.assigns.current_user.user_id
    asset_id = socket.assigns.asset.id

    case Holdings.delete_valuation(uid, asset_id, val_id) do
      :ok ->
        {:ok, reloaded} = load_detail(socket, asset_id)
        {:noreply, put_flash(reloaded, :info, "Valuation deleted.")}

      {:error, _, _, msg} ->
        {:noreply, put_flash(socket, :error, msg)}
    end
  end

  def handle_event("save_edit_holding", params, socket) do
    with_standing(socket, fn s ->
      uid = s.assigns.current_user.user_id
      asset_id = s.assigns.asset.id
      cat = params["category"] || s.assigns.asset.category

      case parse_optional_quantity(cat, params["quantity"]) do
        {:ok, qty} ->
          payload = %{
            "name" => params["name"] || "",
            "category" => cat,
            "notes" => blank_to_nil(params["notes"]),
            "quantity" => qty
          }

          case Holdings.update_asset(uid, asset_id, payload) do
            {:ok, _} ->
              {:ok, reloaded} = load_detail(s, asset_id)

              reloaded
              |> assign(modal: nil, modal_error: nil)
              |> put_flash(:info, "Holding updated.")

            {:error, :validation, fields} ->
              assign(s, :modal_error, format_validation(fields))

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

  def handle_event("delete_holding", _params, socket) do
    uid = socket.assigns.current_user.user_id
    asset_id = socket.assigns.asset.id

    case Holdings.delete_asset(uid, asset_id) do
      :ok ->
        {:noreply,
         socket
         |> put_flash(:info, "Holding deleted.")
         |> push_navigate(to: socket.assigns.list_path)}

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

  defp load_detail(socket, asset_id) do
    uid = socket.assigns.current_user.user_id

    with {:ok, asset} <- Holdings.get_asset(uid, asset_id),
         {:ok, vals} <- Holdings.list_valuations(uid, asset_id) do
      base_currency = socket.assigns.base_currency
      cur_val = to_float(asset.currentValue)

      base_hint =
        if asset.currency != base_currency do
          fx = Fx.Cache.get_fx_rates(base_currency)

          case Fx.Math.to_base(fx, asset.currency) do
            nil -> nil
            factor -> Float.round(cur_val * factor, 2)
          end
        else
          nil
        end

      chart_points =
        vals
        |> Enum.reverse()
        |> Enum.map(fn v -> %{date: v.valuedAt, value: to_float(v.value)} end)

      categories = Holdings.categories_for(asset.kind)

      {:ok,
       socket
       |> assign(:asset, asset)
       |> assign(:valuations, vals)
       |> assign(:chart_points, chart_points)
       |> assign(:base_hint, base_hint)
       |> assign(:categories, categories)
       |> assign(:page_title, "#{asset.name} · Wanaka")
       |> assign(:investor_standing, LiveAuth.compute_ui_standing(uid))}
    else
      _ -> :not_found
    end
  end

  defp parse_number(raw, label) when is_binary(raw) do
    case Float.parse(String.trim(raw)) do
      {num, ""} -> {:ok, num}
      _ -> {:error, "#{label} must be a valid number."}
    end
  end

  defp parse_number(_, label), do: {:error, "#{label} is required."}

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

  defp blank_to_nil(nil), do: nil

  defp blank_to_nil(s) when is_binary(s) do
    case String.trim(s) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp format_validation(fields) do
    Enum.map_join(fields, " · ", fn {k, v} -> "#{k}: #{v}" end)
  end

  defp numeric_input_value(nil), do: ""

  defp numeric_input_value(v) do
    :erlang.float_to_binary(to_float(v), [:compact, decimals: 6])
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="space-y-6">
      <div class="flex flex-wrap items-center justify-between gap-4">
        <div>
          <.link navigate={@list_path} class="text-xs font-medium text-brand-600 hover:underline dark:text-brand-400">
            ← Back to {@section_label}
          </.link>
          <div class="mt-1 flex flex-wrap items-center gap-2.5">
            <h1 class="text-2xl font-bold tracking-tight text-slate-900 dark:text-white">{@asset.name}</h1>
            <span class="rounded-full bg-slate-100 px-2.5 py-0.5 text-xs font-medium text-slate-600 dark:bg-slate-800 dark:text-slate-300">
              {category_label(@asset.category)}
            </span>
            <span class="rounded-full bg-slate-100 px-2.5 py-0.5 text-xs font-medium text-slate-600 dark:bg-slate-800 dark:text-slate-300">
              {@asset.currency}
            </span>
          </div>
          <%= if @asset.notes do %>
            <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">{@asset.notes}</p>
          <% end %>
        </div>

        <div class="flex flex-wrap items-center gap-2">
          <button
            type="button"
            phx-click="open_add_val"
            class="rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white hover:bg-brand-700"
          >
            + Record valuation
          </button>
          <button
            type="button"
            phx-click="open_edit_holding"
            class="rounded-xl border border-slate-300 px-3.5 py-2 text-sm font-medium text-slate-700 hover:bg-slate-50 dark:border-slate-700 dark:text-slate-200 dark:hover:bg-slate-800"
          >
            Edit
          </button>
          <button
            type="button"
            phx-click="delete_holding"
            data-confirm="Delete this item and all its valuation history?"
            class="rounded-xl border border-rose-200 px-3.5 py-2 text-sm font-medium text-rose-600 hover:bg-rose-50 dark:border-rose-900/60 dark:text-rose-400 dark:hover:bg-rose-950/40"
          >
            Delete
          </button>
        </div>
      </div>

      <%= if @gate_error do %>
        <div class="rounded-2xl border border-amber-300 bg-amber-50 p-5 dark:border-amber-800 dark:bg-amber-950/50">
          <div class="flex flex-wrap items-center justify-between gap-4">
            <p class="text-sm text-amber-900 dark:text-amber-200">
              Complete or review your annual investor profile before adding or editing valuations.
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

      <!-- Current value + history chart -->
      <div class="rounded-2xl border border-slate-200 bg-white p-6 shadow-xs dark:border-slate-800 dark:bg-slate-900">
        <div class="flex flex-wrap items-baseline justify-between gap-4">
          <div>
            <p class="text-xs font-semibold uppercase tracking-wider text-slate-400">
              {if @asset.kind == "asset", do: "Current value", else: "Amount owed"}
            </p>
            <p class="mt-1 text-3xl font-bold tracking-tight text-slate-900 dark:text-white">
              {format_money(@asset.currentValue, @asset.currency)}
            </p>
            <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">
              As of {format_date(@asset.currentValueDate)}
              <%= if @base_hint do %>
                · ≈ {format_money(@base_hint, @base_currency)}
              <% end %>
              <%= if @asset.quantity do %>
                · {numeric_input_value(@asset.quantity)} shares
              <% end %>
            </p>
          </div>
        </div>

        <div class="mt-6">
          <.line_chart points={@chart_points} currency={@asset.currency} label={"#{@asset.name} valuation history"} />
        </div>
      </div>

      <!-- Valuation history table -->
      <div class="overflow-hidden rounded-2xl border border-slate-200 bg-white shadow-xs dark:border-slate-800 dark:bg-slate-900">
        <div class="border-b border-slate-200 px-5 py-4 dark:border-slate-800">
          <h2 class="text-base font-semibold text-slate-900 dark:text-white">
            Valuation history ({length(@valuations)})
          </h2>
        </div>

        <div class="divide-y divide-slate-200 dark:divide-slate-800">
          <%= for val <- @valuations do %>
            <div class="flex flex-wrap items-center justify-between gap-4 px-5 py-3.5">
              <div>
                <p class="text-sm font-semibold text-slate-900 dark:text-white">
                  {format_money(val.value, @asset.currency)}
                </p>
                <p class="text-xs text-slate-500 dark:text-slate-400">
                  {format_date(val.valuedAt)}
                  <%= if val.note do %>
                    · {val.note}
                  <% end %>
                </p>
              </div>

              <div class="flex items-center gap-2">
                <button
                  type="button"
                  phx-click="open_edit_val"
                  phx-value-id={val.id}
                  class="rounded-lg px-2.5 py-1 text-xs font-medium text-slate-600 hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-800"
                >
                  Edit
                </button>
                <button
                  type="button"
                  phx-click="delete_val"
                  phx-value-id={val.id}
                  data-confirm="Delete this valuation?"
                  class="rounded-lg px-2.5 py-1 text-xs font-medium text-rose-600 hover:bg-rose-50 dark:text-rose-400 dark:hover:bg-rose-950/40"
                >
                  Delete
                </button>
              </div>
            </div>
          <% end %>
        </div>
      </div>

      <!-- Add / Edit Valuation Modal -->
      <%= if @modal in [:add_val, :edit_val] do %>
        <div class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4 backdrop-blur-xs">
          <div class="w-full max-w-md rounded-2xl border border-slate-200 bg-white p-6 shadow-xl dark:border-slate-800 dark:bg-slate-900">
            <div class="flex items-center justify-between">
              <h2 class="text-lg font-semibold text-slate-900 dark:text-white">
                {if @modal == :add_val, do: "Record valuation", else: "Edit valuation"}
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

            <form phx-submit={if @modal == :add_val, do: "save_add_val", else: "save_edit_val"} class="mt-5 space-y-4">
              <div>
                <label for="val_value" class="block text-sm font-medium text-slate-700 dark:text-slate-300">
                  Value ({@asset.currency})
                </label>
                <input
                  id="val_value"
                  name="value"
                  type="number"
                  step="0.01"
                  min="0"
                  required
                  value={if @editing_val, do: numeric_input_value(@editing_val.value), else: ""}
                  class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                />
              </div>

              <div>
                <label for="val_date" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Date</label>
                <input
                  id="val_date"
                  name="valued_at"
                  type="date"
                  required
                  value={if @editing_val, do: @editing_val.valuedAt, else: Date.to_iso8601(Date.utc_today())}
                  class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                />
              </div>

              <div>
                <label for="val_note" class="block text-sm font-medium text-slate-700 dark:text-slate-300">
                  Note <span class="text-xs font-normal text-slate-400">(optional)</span>
                </label>
                <input
                  id="val_note"
                  name="note"
                  type="text"
                  maxlength="500"
                  value={if @editing_val, do: @editing_val.note || "", else: ""}
                  class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                />
              </div>

              <div class="flex justify-end gap-2 pt-2">
                <button type="button" phx-click="close_modal" class="rounded-xl border border-slate-300 px-4 py-2 text-sm font-medium text-slate-700 dark:border-slate-700 dark:text-slate-200">
                  Cancel
                </button>
                <button type="submit" class="rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white hover:bg-brand-700">
                  Save
                </button>
              </div>
            </form>
          </div>
        </div>
      <% end %>

      <!-- Edit Holding Metadata Modal -->
      <%= if @modal == :edit_holding do %>
        <div class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4 backdrop-blur-xs">
          <div class="w-full max-w-md rounded-2xl border border-slate-200 bg-white p-6 shadow-xl dark:border-slate-800 dark:bg-slate-900">
            <div class="flex items-center justify-between">
              <h2 class="text-lg font-semibold text-slate-900 dark:text-white">Edit holding</h2>
              <button type="button" phx-click="close_modal" class="rounded-lg px-2 py-1 text-sm text-slate-400 hover:bg-slate-100 dark:hover:bg-slate-800">
                ✕
              </button>
            </div>

            <%= if @modal_error do %>
              <div class="mt-4 rounded-xl border border-rose-200 bg-rose-50 px-3.5 py-2.5 text-sm text-rose-800 dark:border-rose-900/60 dark:bg-rose-950/40 dark:text-rose-200">
                {@modal_error}
              </div>
            <% end %>

            <form phx-submit="save_edit_holding" class="mt-5 space-y-4">
              <div>
                <label for="edit_name" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Name</label>
                <input
                  id="edit_name"
                  name="name"
                  type="text"
                  required
                  maxlength="80"
                  value={@asset.name}
                  class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                />
              </div>

              <div>
                <label for="edit_category" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Category</label>
                <select
                  id="edit_category"
                  name="category"
                  phx-change="edit_category_changed"
                  class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                >
                  <%= for cat <- @categories do %>
                    <option value={cat} selected={cat == (@edit_category || @asset.category)}>{category_label(cat)}</option>
                  <% end %>
                </select>
              </div>

              <%= if (@edit_category || @asset.category) == "equity" do %>
                <div>
                  <label for="edit_quantity" class="block text-sm font-medium text-slate-700 dark:text-slate-300">
                    Shares / units <span class="text-xs font-normal text-slate-400">(optional)</span>
                  </label>
                  <input
                    id="edit_quantity"
                    name="quantity"
                    type="number"
                    step="any"
                    min="0"
                    value={numeric_input_value(@asset.quantity)}
                    class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                  />
                </div>
              <% end %>

              <div>
                <label for="edit_notes" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Notes</label>
                <textarea
                  id="edit_notes"
                  name="notes"
                  rows="2"
                  maxlength="500"
                  class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                >{@asset.notes || ""}</textarea>
              </div>

              <div class="flex justify-end gap-2 pt-2">
                <button type="button" phx-click="close_modal" class="rounded-xl border border-slate-300 px-4 py-2 text-sm font-medium text-slate-700 dark:border-slate-700 dark:text-slate-200">
                  Cancel
                </button>
                <button type="submit" class="rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white hover:bg-brand-700">
                  Save changes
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
