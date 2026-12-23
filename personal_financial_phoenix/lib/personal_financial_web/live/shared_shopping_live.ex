defmodule PersonalFinancialWeb.SharedShoppingLive do
  @moduledoc """
  Public, guest-accessible shopping list LiveView (`/shared/shopping/:token`).

  Works for anyone with the link — no Wanaka account required. Recipients can
  ONLY mark items as purchased/unpurchased and update item prices while the
  list is open. Live-syncs in real time with the list owner via PubSub and
  offers a one-tap deep link (`wanaka://shared/shopping/:token`) to open the
  list directly in the installed iOS/Android app.
  """
  use PersonalFinancialWeb, :live_view

  alias PersonalFinancial.{Events, Shopping}

  @impl true
  def mount(%{"token" => token}, _session, socket) do
    if connected?(socket), do: Events.subscribe_shared_shopping(token)

    socket =
      socket
      |> assign(:token, token)
      |> assign(:editing_item, nil)
      |> assign(:modal_error, nil)
      |> assign(:action_error, nil)
      |> load_shared(token)

    {:ok, socket}
  end

  @impl true
  def handle_info({:shared_shopping_event, :revoked}, socket) do
    {:noreply,
     socket
     |> assign(:list, nil)
     |> assign(:editing_item, nil)
     |> assign(:not_found_reason, "This shared shopping list link was turned off by its owner.")}
  end

  def handle_info({:shared_shopping_event, :updated}, socket) do
    {:noreply, load_shared(socket, socket.assigns.token)}
  end

  def handle_info(_, socket), do: {:noreply, socket}

  @impl true
  def handle_event("toggle_purchased", %{"id" => item_id}, socket) do
    case socket.assigns.list do
      nil ->
        {:noreply, socket}

      list ->
        case Enum.find(list.items, &(&1.id == item_id)) do
          nil ->
            {:noreply, socket}

          item ->
            case Shopping.patch_shared_shopping_item(socket.assigns.token, item_id, %{"purchased" => !item.purchased}) do
              {:ok, _} ->
                {:noreply, socket |> assign(:action_error, nil) |> load_shared(socket.assigns.token)}

              err ->
                {:noreply, assign(socket, :action_error, format_err(err))}
            end
        end
    end
  end

  def handle_event("open_price_modal", %{"id" => item_id}, socket) do
    with %{status: "open", items: items} <- socket.assigns.list,
         %{} = item <- Enum.find(items, &(&1.id == item_id)) do
      {:noreply, assign(socket, editing_item: item, modal_error: nil)}
    else
      _ -> {:noreply, socket}
    end
  end

  def handle_event("close_modal", _params, socket) do
    {:noreply, assign(socket, editing_item: nil, modal_error: nil)}
  end

  def handle_event("save_price", params, socket) do
    case socket.assigns.editing_item do
      nil ->
        {:noreply, socket}

      item ->
        with {:ok, up} <- parse_opt_float(params["unit_price"], "Unit price"),
             {:ok, tp} <- parse_opt_float(params["total_price"], "Total price") do
          purchased? = params["purchased"] in ["true", "on", "1", true]

          payload =
            %{"purchased" => purchased?}
            |> maybe_put_price("unitPrice", params["unit_price"], up, item.unitPrice)
            |> maybe_put_price("totalPrice", params["total_price"], tp, item.totalPrice)

          case Shopping.patch_shared_shopping_item(socket.assigns.token, item.id, payload) do
            {:ok, _} ->
              {:noreply,
               socket
               |> assign(editing_item: nil, modal_error: nil, action_error: nil)
               |> load_shared(socket.assigns.token)}

            err ->
              {:noreply, assign(socket, :modal_error, format_err(err))}
          end
        else
          {:error, msg} -> {:noreply, assign(socket, :modal_error, msg)}
        end
    end
  end

  defp maybe_put_price(map, key, raw, parsed, existing) do
    existing_str = num_str(existing)
    trimmed = String.trim(raw || "")

    if trimmed == existing_str do
      map
    else
      Map.put(map, key, parsed)
    end
  end

  defp load_shared(socket, token) do
    case Shopping.get_shared_shopping_list(token) do
      {:ok, detail} ->
        socket
        |> assign(:list, detail)
        |> assign(:not_found_reason, nil)
        |> assign(:page_title, "#{detail.title || detail.store.name} · Shared Shopping List")

      _ ->
        socket
        |> assign(:list, nil)
        |> assign(:not_found_reason, "This shared shopping list link is invalid or has been revoked.")
        |> assign(:page_title, "Shared Shopping List · Wanaka")
    end
  end

  defp parse_opt_float(nil, _label), do: {:ok, nil}

  defp parse_opt_float(raw, label) when is_binary(raw) do
    case String.trim(raw) do
      "" ->
        {:ok, nil}

      t ->
        case Float.parse(t) do
          {n, ""} when n >= 0 -> {:ok, n}
          _ -> {:error, "#{label} must be a non-negative number."}
        end
    end
  end

  defp num_str(nil), do: ""
  defp num_str(v), do: :erlang.float_to_binary(to_float(v), [:compact, decimals: 4])

  defp format_err({:error, :validation, fields}),
    do: Enum.map_join(fields, " · ", fn {k, v} -> "#{k}: #{v}" end)

  defp format_err({:error, :bad_request, msg}), do: msg
  defp format_err({:error, _, _, msg}), do: msg
  defp format_err(_), do: "Couldn't update item."

  defp progress_pct(%{itemCount: 0}), do: 0
  defp progress_pct(%{itemCount: total, purchasedCount: done}), do: round(done * 100 / total)

  @impl true
  def render(assigns) do
    ~H"""
    <div class="mx-auto max-w-2xl px-4 py-6 sm:px-6 sm:py-10">
      <!-- Top bar -->
      <div class="mb-6 flex flex-wrap items-center justify-between gap-3">
        <.link navigate="/" class="flex items-center gap-2.5">
          <span class="flex size-8 items-center justify-center rounded-lg bg-gradient-to-br from-brand-500 to-sky-500 text-sm font-bold text-white shadow-sm">
            W
          </span>
          <div>
            <span class="block text-sm font-semibold tracking-tight text-slate-900 dark:text-white">Wanaka</span>
            <span class="block text-[11px] text-slate-500 dark:text-slate-400">Shared shopping list</span>
          </div>
        </.link>

        <%= if @list do %>
          <a
            href={"wanaka://shared/shopping/#{@token}"}
            class="inline-flex items-center gap-1.5 rounded-xl border border-brand-200 bg-brand-50 px-3 py-1.5 text-xs font-semibold text-brand-700 transition hover:bg-brand-100 dark:border-brand-500/30 dark:bg-brand-500/15 dark:text-brand-300"
          >
            <svg class="size-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true">
              <path stroke-linecap="round" stroke-linejoin="round" d="M13.5 6H5.25A2.25 2.25 0 003 8.25v10.5A2.25 2.25 0 005.25 21h10.5A2.25 2.25 0 0018 18.75V10.5m-10.5 6L21 3m0 0h-5.25M21 3v5.25" />
            </svg>
            Open in app
          </a>
        <% end %>
      </div>

      <%= if is_nil(@list) do %>
        <div class="rounded-2xl border border-slate-200 bg-white p-10 text-center shadow-xs dark:border-slate-800 dark:bg-slate-900">
          <div class="mx-auto flex size-12 items-center justify-center rounded-2xl bg-slate-100 text-slate-500 dark:bg-slate-800 dark:text-slate-400">
            <svg class="size-6" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" aria-hidden="true">
              <path stroke-linecap="round" stroke-linejoin="round" d="M13.181 8.68a4.503 4.503 0 011.903 6.405m-9.768-2.782L3.56 14.06a4.5 4.5 0 006.364 6.365l3.129-3.129m5.614-5.615l1.757-1.757a4.5 4.5 0 00-6.364-6.365l-4.5 4.5c-.258.26-.479.541-.661.84m1.903 6.405a4.495 4.495 0 01-1.242-.88 4.483 4.483 0 01-1.062-1.683m6.587 2.345l5.907 5.907m-5.907-5.907L8.898 8.898M2.991 2.99 8.898 8.9" />
            </svg>
          </div>
          <h1 class="mt-4 text-lg font-semibold text-slate-900 dark:text-white">Link unavailable</h1>
          <p class="mt-1.5 text-sm text-slate-500 dark:text-slate-400">
            {@not_found_reason}
          </p>
        </div>
      <% else %>
        <div class="space-y-5">
          <!-- List Header Card -->
          <div class="rounded-2xl border border-slate-200 bg-white p-6 shadow-xs dark:border-slate-800 dark:bg-slate-900">
            <div class="flex flex-wrap items-start justify-between gap-3">
              <div>
                <div class="flex flex-wrap items-center gap-2">
                  <h1 class="text-xl font-bold tracking-tight text-slate-900 dark:text-white">
                    {@list.title || @list.store.name}
                  </h1>
                  <span class={[
                    "rounded-full px-2.5 py-0.5 text-xs font-semibold",
                    @list.status == "completed" && "bg-emerald-50 text-emerald-700 dark:bg-emerald-950/60 dark:text-emerald-300",
                    @list.status != "completed" && "bg-amber-50 text-amber-700 dark:bg-amber-950/60 dark:text-amber-300"
                  ]}>
                    {String.capitalize(@list.status)}
                  </span>
                </div>
                <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">
                  {@list.store.name}
                  <%= if @list.store.address do %>
                    · {@list.store.address}
                  <% end %>
                  · {format_date(@list.shoppingDate)}
                </p>
                <%= if @list.notes do %>
                  <p class="mt-2 rounded-xl bg-slate-50 px-3 py-2 text-xs text-slate-600 dark:bg-slate-950/60 dark:text-slate-300">
                    {@list.notes}
                  </p>
                <% end %>
              </div>

              <div class="text-right tabular-nums">
                <p class="text-[11px] font-semibold uppercase tracking-wide text-slate-400">Purchased total</p>
                <p class="mt-0.5 text-2xl font-bold text-slate-900 dark:text-white">
                  {format_money(@list.totalAmount, @list.currency)}
                </p>
              </div>
            </div>

            <!-- Progress bar -->
            <div class="mt-4">
              <div class="flex items-center justify-between text-xs text-slate-500 dark:text-slate-400">
                <span>{@list.purchasedCount} of {@list.itemCount} items bought</span>
                <span class="font-semibold tabular-nums">{progress_pct(@list)}%</span>
              </div>
              <div class="mt-1.5 h-2 w-full overflow-hidden rounded-full bg-slate-100 dark:bg-slate-800">
                <div
                  class="h-full rounded-full bg-brand-500 transition-all duration-300"
                  style={"width: #{progress_pct(@list)}%"}
                />
              </div>
            </div>

            <div class="mt-4 rounded-xl border border-slate-200/80 bg-slate-50/70 px-3.5 py-2.5 text-xs text-slate-600 dark:border-slate-800 dark:bg-slate-950/40 dark:text-slate-400">
              <%= if @list.status == "open" do %>
                Shared access: tap any item to mark it as bought or update its price. Changes sync live with the list owner.
              <% else %>
                This shopping trip has been completed by its owner and is now read-only.
              <% end %>
            </div>
          </div>

          <%= if @action_error do %>
            <.modal_alert tone={:error} message={@action_error} />
          <% end %>

          <!-- Items Checklist -->
          <div class="rounded-2xl border border-slate-200 bg-white shadow-xs dark:border-slate-800 dark:bg-slate-900">
            <div class="border-b border-slate-100 px-5 py-3.5 dark:border-slate-800">
              <h2 class="text-sm font-semibold text-slate-900 dark:text-white">
                Items ({length(@list.items)})
              </h2>
            </div>

            <%= if @list.items == [] do %>
              <div class="px-6 py-12 text-center text-sm text-slate-500 dark:text-slate-400">
                No items in this shopping list yet.
              </div>
            <% else %>
              <div class="divide-y divide-slate-100 dark:divide-slate-800">
                <%= for item <- @list.items do %>
                  <div class="flex items-center justify-between gap-3 px-4 py-3.5 sm:px-5">
                    <div class="flex min-w-0 items-center gap-3.5">
                      <button
                        type="button"
                        phx-click="toggle_purchased"
                        phx-value-id={item.id}
                        disabled={@list.status != "open"}
                        aria-label={if item.purchased, do: "Mark #{item.product.name} as not bought", else: "Mark #{item.product.name} as bought"}
                        class={[
                          "flex size-6 shrink-0 items-center justify-center rounded-lg border text-xs font-bold transition disabled:cursor-not-allowed disabled:opacity-60",
                          item.purchased && "border-brand-600 bg-brand-600 text-white",
                          !item.purchased && "border-slate-300 bg-white hover:border-brand-400 dark:border-slate-600 dark:bg-slate-950"
                        ]}
                      >
                        <%= if item.purchased do %>
                          <svg class="size-3.5" viewBox="0 0 20 20" fill="currentColor" aria-hidden="true">
                            <path fill-rule="evenodd" d="M16.704 4.153a.75.75 0 01.143 1.052l-8 10.5a.75.75 0 01-1.127.075l-4.5-4.5a.75.75 0 011.06-1.06l3.894 3.893 7.48-9.817a.75.75 0 011.05-.143z" clip-rule="evenodd" />
                          </svg>
                        <% end %>
                      </button>

                      <div class="min-w-0">
                        <p class={[
                          "truncate text-sm font-medium",
                          item.purchased && "text-slate-400 line-through dark:text-slate-500",
                          !item.purchased && "text-slate-900 dark:text-white"
                        ]}>
                          {item.product.name}
                        </p>
                        <p class="mt-0.5 text-xs text-slate-500 dark:text-slate-400">
                          {num_str(item.quantity)} {item.unit}
                          <%= if item.product.brand do %>
                            · {item.product.brand}
                          <% end %>
                          <%= if item.product.presentation do %>
                            · {item.product.presentation}
                          <% end %>
                          <%= if item.notes do %>
                            · {item.notes}
                          <% end %>
                        </p>
                      </div>
                    </div>

                    <div class="flex shrink-0 items-center gap-2.5">
                      <div class="text-right tabular-nums">
                        <p class="text-sm font-semibold text-slate-900 dark:text-white">
                          {if item.totalPrice, do: format_money(item.totalPrice, @list.currency), else: "—"}
                        </p>
                        <%= if item.unitPrice do %>
                          <p class="text-[11px] text-slate-400">
                            {format_money(item.unitPrice, @list.currency)} / {item.unit}
                          </p>
                        <% end %>
                      </div>

                      <%= if @list.status == "open" do %>
                        <button
                          type="button"
                          phx-click="open_price_modal"
                          phx-value-id={item.id}
                          class="rounded-xl border border-slate-200 px-2.5 py-1.5 text-xs font-medium text-slate-700 transition hover:bg-slate-50 dark:border-slate-700 dark:text-slate-200 dark:hover:bg-slate-800"
                        >
                          Price
                        </button>
                      <% end %>
                    </div>
                  </div>
                <% end %>
              </div>
            <% end %>
          </div>
        </div>
      <% end %>

      <!-- RESTRICTED PRICE & PURCHASED MODAL -->
      <%= if @editing_item do %>
        <.modal_sheet
          id="shared-item-price-modal"
          title={"Update price · #{@editing_item.product.name}"}
          subtitle={"#{num_str(@editing_item.quantity)} #{@editing_item.unit} · #{@list.currency}"}
          icon={:tag}
          tone={:brand}
          size={:sm}
          form_submit="save_price"
        >
          <%= if @modal_error do %>
            <.modal_alert tone={:error} message={@modal_error} />
          <% end %>

          <div class="rounded-xl border border-slate-200/80 bg-slate-50/60 p-4 dark:border-slate-800 dark:bg-slate-950/40">
            <div class="grid gap-3 sm:grid-cols-2">
              <div>
                <div class="flex h-5 items-center justify-between">
                  <label for="shared_unit_price" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                    Unit price
                  </label>
                </div>
                <input
                  id="shared_unit_price"
                  name="unit_price"
                  type="number"
                  step="any"
                  min="0"
                  placeholder="Optional"
                  value={num_str(@editing_item.unitPrice)}
                  class={modal_input_class()}
                />
              </div>
              <div>
                <div class="flex h-5 items-center justify-between">
                  <label for="shared_total_price" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                    Total price
                  </label>
                </div>
                <input
                  id="shared_total_price"
                  name="total_price"
                  type="number"
                  step="any"
                  min="0"
                  placeholder="Optional"
                  value={num_str(@editing_item.totalPrice)}
                  class={modal_input_class()}
                />
              </div>
            </div>
            <p class="mt-2 text-[11px] text-slate-500 dark:text-slate-400">
              Enter either the unit price or total price — the other will be calculated automatically.
            </p>
          </div>

          <label class="flex cursor-pointer items-center justify-between gap-3 rounded-xl border border-slate-200 bg-white px-4 py-3 transition hover:bg-slate-50 dark:border-slate-800 dark:bg-slate-950/50 dark:hover:bg-slate-800/60">
            <div>
              <p class="text-sm font-medium text-slate-900 dark:text-white">Mark as bought</p>
              <p class="text-xs text-slate-500 dark:text-slate-400">Check this item off the shopping list.</p>
            </div>
            <input
              type="checkbox"
              name="purchased"
              value="true"
              checked={@editing_item.purchased}
              class="size-4 rounded border-slate-300 text-brand-600 focus:ring-brand-500"
            />
          </label>

          <:footer>
            <button type="button" phx-click="close_modal" class={modal_cancel_button_class()}>
              Cancel
            </button>
            <button type="submit" class={modal_primary_button_class()}>
              Save price
            </button>
          </:footer>
        </.modal_sheet>
      <% end %>
    </div>
    """
  end
end
