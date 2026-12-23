defmodule PersonalFinancialWeb.ShoppingLive do
  @moduledoc """
  Shopping LiveView (`/shopping`):
  tabbed view for Shopping Lists, Stores, and Products + Cross-Store Price
  Comparison, with investor-profile write gating and Phoenix PubSub live sync.
  """
  use PersonalFinancialWeb, :live_view

  alias PersonalFinancial.{Events, Expenses, InvestorProfiles, Preferences, Shopping}
  alias PersonalFinancialWeb.LiveAuth

  @impl true
  def mount(_params, _session, socket) do
    uid = socket.assigns.current_user.user_id
    if connected?(socket), do: Events.subscribe(uid)

    {:ok,
     socket
     |> assign(:page_title, "Shopping · Wanaka")
     |> assign(:current_path, "/shopping")
     |> assign(:tab, "lists")
     |> assign(:status_filter, "all")
     |> assign(:product_query, "")
     |> assign(:modal, nil)
     |> assign(:editing, nil)
     |> assign(:price_comparison, nil)
     |> assign(:modal_error, nil)
     |> assign(:gate_error, false)
     |> load_all()}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    tab = if params["tab"] in ~w(lists stores products), do: params["tab"], else: socket.assigns.tab
    {:noreply, assign(socket, :tab, tab)}
  end

  @impl true
  def handle_info({:user_event, event}, socket)
      when event in [:shopping_changed, :preferences_changed, :investor_profile_changed] do
    uid = socket.assigns.current_user.user_id

    socket =
      socket
      |> assign(:base_currency, Preferences.get_preferences(uid).baseCurrency)
      |> assign(:investor_standing, LiveAuth.compute_ui_standing(uid))
      |> load_all()

    {:noreply, socket}
  end

  def handle_info({:user_event, _}, socket), do: {:noreply, socket}

  @impl true
  def handle_event("select_tab", %{"tab" => tab}, socket) when tab in ~w(lists stores products) do
    {:noreply, assign(socket, tab: tab, price_comparison: nil)}
  end

  def handle_event("filter_status", %{"status" => st}, socket) when st in ~w(all open completed) do
    {:noreply, socket |> assign(:status_filter, st) |> load_lists()}
  end

  def handle_event("search_products", %{"q" => q}, socket) do
    {:noreply, socket |> assign(:product_query, q) |> load_products()}
  end

  def handle_event("open_modal", %{"kind" => kind}, socket)
      when kind in ~w(new_list new_store new_product) do
    with_standing(socket, fn s ->
      assign(s, modal: String.to_existing_atom(kind), editing: nil, modal_error: nil, gate_error: false)
    end)
  end

  def handle_event("open_edit_store", %{"id" => id}, socket) do
    with_standing(socket, fn s ->
      case Enum.find(s.assigns.stores, &(&1.id == id)) do
        nil -> put_flash(s, :error, "Store not found.")
        st -> assign(s, modal: :edit_store, editing: st, modal_error: nil, gate_error: false)
      end
    end)
  end

  def handle_event("open_edit_product", %{"id" => id}, socket) do
    with_standing(socket, fn s ->
      case Enum.find(s.assigns.products, &(&1.id == id)) do
        nil -> put_flash(s, :error, "Product not found.")
        p -> assign(s, modal: :edit_product, editing: p, modal_error: nil, gate_error: false)
      end
    end)
  end

  def handle_event("close_modal", _params, socket) do
    {:noreply, assign(socket, modal: nil, editing: nil, modal_error: nil, gate_error: false, price_comparison: nil)}
  end

  def handle_event("save_list", params, socket) do
    with_standing(socket, fn s ->
      uid = s.assigns.current_user.user_id

      payload = %{
        "storeId" => params["store_id"] || "",
        "title" => blank_to_nil(params["title"]),
        "shoppingDate" => params["shopping_date"] || Date.to_iso8601(Date.utc_today()),
        "currency" => params["currency"] || s.assigns.base_currency,
        "category" => params["category"] || "groceries",
        "notes" => blank_to_nil(params["notes"]),
        "items" => []
      }

      case Shopping.create_shopping_list(uid, payload) do
        {:ok, created} ->
          s
          |> assign(modal: nil, modal_error: nil)
          |> put_flash(:info, "Shopping list created.")
          |> push_navigate(to: "/shopping/#{created.id}")

        err ->
          assign(s, :modal_error, format_err(err))
      end
    end)
  end

  def handle_event("duplicate_list", %{"id" => id}, socket) do
    with_standing(socket, fn s ->
      uid = s.assigns.current_user.user_id

      case Shopping.duplicate_shopping_list(uid, id) do
        {:ok, created} ->
          count = created.itemCount
          suffix = if(count == 1, do: "1 item", else: "#{count} items")

          s
          |> put_flash(:info, "Duplicated shopping list (#{suffix}).")
          |> push_navigate(to: "/shopping/#{created.id}")

        err ->
          put_flash(s, :error, format_err(err))
      end
    end)
  end

  def handle_event("save_store", params, socket) do
    with_standing(socket, fn s ->
      uid = s.assigns.current_user.user_id

      with {:ok, lat} <- parse_opt_float(params["latitude"], "Latitude"),
           {:ok, lon} <- parse_opt_float(params["longitude"], "Longitude") do
        payload = %{
          "name" => params["name"] || "",
          "address" => blank_to_nil(params["address"]),
          "latitude" => lat,
          "longitude" => lon
        }

        res =
          case s.assigns.modal do
            :edit_store -> Shopping.update_store(uid, s.assigns.editing.id, payload)
            _ -> Shopping.create_store(uid, payload)
          end

        case res do
          {:ok, _} ->
            s
            |> assign(modal: nil, editing: nil, modal_error: nil)
            |> put_flash(:info, if(s.assigns.modal == :edit_store, do: "Store updated.", else: "Store added."))
            |> load_all()

          err ->
            assign(s, :modal_error, format_err(err))
        end
      else
        {:error, msg} -> assign(s, :modal_error, msg)
      end
    end)
  end

  def handle_event("delete_store", %{"id" => id}, socket) do
    uid = socket.assigns.current_user.user_id

    case Shopping.delete_store(uid, id) do
      :ok -> {:noreply, socket |> put_flash(:info, "Store deleted.") |> load_all()}
      {:error, _, _, msg} -> {:noreply, put_flash(socket, :error, msg)}
    end
  end

  def handle_event("save_product", params, socket) do
    with_standing(socket, fn s ->
      uid = s.assigns.current_user.user_id

      payload = %{
        "name" => params["name"] || "",
        "brand" => blank_to_nil(params["brand"]),
        "presentation" => blank_to_nil(params["presentation"]),
        "defaultUnit" => params["default_unit"] || "unit"
      }

      res =
        case s.assigns.modal do
          :edit_product -> Shopping.update_product(uid, s.assigns.editing.id, payload)
          _ -> Shopping.create_product(uid, payload)
        end

      case res do
        {:ok, _} ->
          s
          |> assign(modal: nil, editing: nil, modal_error: nil)
          |> put_flash(:info, if(s.assigns.modal == :edit_product, do: "Product updated.", else: "Product added."))
          |> load_all()

        err ->
          assign(s, :modal_error, format_err(err))
      end
    end)
  end

  def handle_event("delete_product", %{"id" => id}, socket) do
    uid = socket.assigns.current_user.user_id

    case Shopping.delete_product(uid, id) do
      :ok -> {:noreply, socket |> put_flash(:info, "Product deleted.") |> load_all()}
      {:error, _, _, msg} -> {:noreply, put_flash(socket, :error, msg)}
    end
  end

  def handle_event("compare_prices", %{"id" => id}, socket) do
    uid = socket.assigns.current_user.user_id

    case Shopping.product_prices(uid, id, socket.assigns.base_currency) do
      {:ok, cmp} -> {:noreply, assign(socket, :price_comparison, cmp)}
      {:error, _, _, msg} -> {:noreply, put_flash(socket, :error, msg)}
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

  defp load_all(socket) do
    socket |> load_stores() |> load_products() |> load_lists()
  end

  defp load_stores(socket) do
    uid = socket.assigns.current_user.user_id
    assign(socket, :stores, Shopping.list_stores(uid))
  end

  defp load_products(socket) do
    uid = socket.assigns.current_user.user_id
    assign(socket, :products, Shopping.list_products(uid, socket.assigns.product_query))
  end

  defp load_lists(socket) do
    uid = socket.assigns.current_user.user_id
    opts = if socket.assigns.status_filter == "all", do: %{}, else: %{status: socket.assigns.status_filter}
    assign(socket, :lists, Shopping.list_shopping_lists(uid, opts))
  end

  defp parse_opt_float(nil, _label), do: {:ok, nil}

  defp parse_opt_float(raw, label) when is_binary(raw) do
    case String.trim(raw) do
      "" ->
        {:ok, nil}

      trimmed ->
        case Float.parse(trimmed) do
          {n, ""} -> {:ok, n}
          _ -> {:error, "#{label} must be a valid number."}
        end
    end
  end

  defp blank_to_nil(nil), do: nil

  defp blank_to_nil(s) when is_binary(s) do
    case String.trim(s) do
      "" -> nil
      t -> t
    end
  end

  defp format_err({:error, :validation, fields}),
    do: Enum.map_join(fields, " · ", fn {k, v} -> "#{k}: #{v}" end)

  defp format_err({:error, :bad_request, msg}), do: msg
  defp format_err({:error, _, _, msg}), do: msg
  defp format_err(_), do: "Could not save changes."

  @impl true
  def render(assigns) do
    ~H"""
    <div class="space-y-6">
      <div class="flex flex-wrap items-center justify-between gap-4">
        <div>
          <h1 class="text-2xl font-bold tracking-tight text-slate-900 dark:text-white">Shopping</h1>
          <p class="mt-0.5 text-sm text-slate-500 dark:text-slate-400">
            Organize grocery trips, reusable products, and cross-store price comparisons.
          </p>
        </div>

        <div class="flex flex-wrap items-center gap-2">
          <%= case @tab do %>
            <% "lists" -> %>
              <button
                type="button"
                phx-click="open_modal"
                phx-value-kind="new_list"
                class="rounded-xl bg-brand-600 px-4 py-2.5 text-sm font-semibold text-white shadow-xs hover:bg-brand-700"
              >
                + New list
              </button>
            <% "stores" -> %>
              <button
                type="button"
                phx-click="open_modal"
                phx-value-kind="new_store"
                class="rounded-xl bg-brand-600 px-4 py-2.5 text-sm font-semibold text-white shadow-xs hover:bg-brand-700"
              >
                + Add store
              </button>
            <% "products" -> %>
              <button
                type="button"
                phx-click="open_modal"
                phx-value-kind="new_product"
                class="rounded-xl bg-brand-600 px-4 py-2.5 text-sm font-semibold text-white shadow-xs hover:bg-brand-700"
              >
                + Add product
              </button>
          <% end %>
        </div>
      </div>

      <!-- Tabs -->
      <div class="inline-flex rounded-xl border border-slate-200 bg-white p-1 shadow-xs dark:border-slate-800 dark:bg-slate-900">
        <%= for {key, label, count} <- [
              {"lists", "Shopping lists", length(@lists)},
              {"stores", "Stores", length(@stores)},
              {"products", "Products & prices", length(@products)}
            ] do %>
          <button
            type="button"
            phx-click="select_tab"
            phx-value-tab={key}
            class={[
              "rounded-lg px-3.5 py-1.5 text-sm font-medium transition-colors",
              @tab == key && "bg-brand-50 text-brand-700 dark:bg-brand-500/15 dark:text-brand-400",
              @tab != key && "text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-white"
            ]}
          >
            {label} <span class="ml-1 text-xs opacity-70">({count})</span>
          </button>
        <% end %>
      </div>

      <%= if @gate_error do %>
        <div class="rounded-2xl border border-amber-300 bg-amber-50 p-5 dark:border-amber-800 dark:bg-amber-950/50">
          <div class="flex flex-wrap items-center justify-between gap-4">
            <p class="text-sm text-amber-900 dark:text-amber-200">
              Complete or review your annual investor profile before creating or editing shopping records.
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

      <!-- LISTS TAB -->
      <%= if @tab == "lists" do %>
        <div class="flex items-center gap-2">
          <%= for {st, label} <- [{"all", "All"}, {"open", "Open"}, {"completed", "Completed"}] do %>
            <button
              type="button"
              phx-click="filter_status"
              phx-value-status={st}
              class={[
                "rounded-lg px-3 py-1 text-xs font-semibold transition-colors",
                @status_filter == st && "bg-slate-900 text-white dark:bg-white dark:text-slate-900",
                @status_filter != st && "bg-white text-slate-600 ring-1 ring-slate-200 hover:bg-slate-50 dark:bg-slate-900 dark:text-slate-300 dark:ring-slate-800"
              ]}
            >
              {label}
            </button>
          <% end %>
        </div>

        <%= if @lists == [] do %>
          <div class="rounded-2xl border border-dashed border-slate-300 bg-white p-10 text-center dark:border-slate-700 dark:bg-slate-900">
            <%= if @stores == [] do %>
              <p class="text-sm text-slate-600 dark:text-slate-400">Add a store first so you can create your first shopping list.</p>
              <button
                type="button"
                phx-click="select_tab"
                phx-value-tab="stores"
                class="mt-4 rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white hover:bg-brand-700"
              >
                Go to Stores
              </button>
            <% else %>
              <p class="text-sm text-slate-600 dark:text-slate-400">No shopping lists match this filter yet.</p>
              <button
                type="button"
                phx-click="open_modal"
                phx-value-kind="new_list"
                class="mt-4 rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white hover:bg-brand-700"
              >
                Create shopping list
              </button>
            <% end %>
          </div>
        <% else %>
          <div class="grid gap-4 sm:grid-cols-2">
            <%= for lst <- @lists do %>
              <div class="group flex flex-col justify-between rounded-2xl border border-slate-200 bg-white p-5 shadow-xs transition-colors hover:border-brand-400 dark:border-slate-800 dark:bg-slate-900 dark:hover:border-brand-600">
                <.link navigate={"/shopping/#{lst.id}"} class="block">
                  <div class="flex items-start justify-between gap-3">
                    <div class="min-w-0">
                      <div class="flex items-center gap-2">
                        <h2 class="truncate text-base font-semibold text-slate-900 dark:text-white">
                          {lst.title || lst.store.name}
                        </h2>
                        <span class={[
                          "rounded-full px-2.5 py-0.5 text-[11px] font-semibold",
                          lst.status == "completed" && "bg-emerald-50 text-emerald-700 dark:bg-emerald-950/60 dark:text-emerald-300",
                          lst.status != "completed" && "bg-amber-50 text-amber-700 dark:bg-amber-950/60 dark:text-amber-300"
                        ]}>
                          {String.capitalize(lst.status)}
                        </span>
                      </div>
                      <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">
                        {lst.store.name} · {format_date(lst.shoppingDate)} · {category_label(lst.category)}
                      </p>
                    </div>
                    <div class="text-right">
                      <p class="text-base font-bold text-slate-900 dark:text-white">
                        {format_money(lst.totalAmount, lst.currency)}
                      </p>
                      <p class="text-xs text-slate-500 dark:text-slate-400">
                        {lst.purchasedCount}/{lst.itemCount} bought
                      </p>
                    </div>
                  </div>
                </.link>

                <div class="mt-3 flex items-center justify-end border-t border-slate-100 pt-2.5 dark:border-slate-800">
                  <button
                    type="button"
                    phx-click="duplicate_list"
                    phx-value-id={lst.id}
                    class="inline-flex items-center gap-1.5 rounded-lg px-2.5 py-1 text-xs font-medium text-slate-600 transition-colors hover:bg-slate-100 hover:text-slate-900 dark:text-slate-300 dark:hover:bg-slate-800 dark:hover:text-white"
                  >
                    <svg class="size-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                      <rect width="14" height="14" x="8" y="8" rx="2" ry="2" />
                      <path d="M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2" />
                    </svg>
                    <span>Duplicate</span>
                  </button>
                </div>
              </div>
            <% end %>
          </div>
        <% end %>
      <% end %>

      <!-- STORES TAB -->
      <%= if @tab == "stores" do %>
        <%= if @stores == [] do %>
          <div class="rounded-2xl border border-dashed border-slate-300 bg-white p-10 text-center dark:border-slate-700 dark:bg-slate-900">
            <p class="text-sm text-slate-600 dark:text-slate-400">No stores saved yet.</p>
            <button
              type="button"
              phx-click="open_modal"
              phx-value-kind="new_store"
              class="mt-4 rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white hover:bg-brand-700"
            >
              Add your first store
            </button>
          </div>
        <% else %>
          <div class="divide-y divide-slate-200 overflow-hidden rounded-2xl border border-slate-200 bg-white shadow-xs dark:divide-slate-800 dark:border-slate-800 dark:bg-slate-900">
            <%= for st <- @stores do %>
              <div class="flex flex-wrap items-center justify-between gap-4 px-5 py-4">
                <div>
                  <p class="text-sm font-semibold text-slate-900 dark:text-white">{st.name}</p>
                  <p class="text-xs text-slate-500 dark:text-slate-400">
                    {st.address || "No address set"}
                    <%= if st.latitude && st.longitude do %>
                      · ({Float.round(st.latitude, 4)}, {Float.round(st.longitude, 4)})
                    <% end %>
                  </p>
                </div>
                <div class="flex items-center gap-2">
                  <button
                    type="button"
                    phx-click="open_edit_store"
                    phx-value-id={st.id}
                    class="rounded-lg px-2.5 py-1 text-xs font-medium text-slate-600 hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-800"
                  >
                    Edit
                  </button>
                  <button
                    type="button"
                    phx-click="delete_store"
                    phx-value-id={st.id}
                    data-confirm="Delete this store?"
                    class="rounded-lg px-2.5 py-1 text-xs font-medium text-rose-600 hover:bg-rose-50 dark:text-rose-400 dark:hover:bg-rose-950/40"
                  >
                    Delete
                  </button>
                </div>
              </div>
            <% end %>
          </div>
        <% end %>
      <% end %>

      <!-- PRODUCTS TAB -->
      <%= if @tab == "products" do %>
        <form id="product-search-form" phx-change="search_products" class="max-w-md">
          <input
            type="search"
            name="q"
            value={@product_query}
            placeholder="Search products by name, brand, or presentation..."
            class="w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-900 dark:text-white"
          />
        </form>

        <%= if @products == [] do %>
          <div class="rounded-2xl border border-dashed border-slate-300 bg-white p-10 text-center dark:border-slate-700 dark:bg-slate-900">
            <p class="text-sm text-slate-600 dark:text-slate-400">No products found.</p>
          </div>
        <% else %>
          <div class="divide-y divide-slate-200 overflow-hidden rounded-2xl border border-slate-200 bg-white shadow-xs dark:divide-slate-800 dark:border-slate-800 dark:bg-slate-900">
            <%= for prod <- @products do %>
              <div class="flex flex-wrap items-center justify-between gap-4 px-5 py-4">
                <div>
                  <p class="text-sm font-semibold text-slate-900 dark:text-white">
                    {prod.name}
                    <%= if prod.brand do %>
                      <span class="font-normal text-slate-500">· {prod.brand}</span>
                    <% end %>
                  </p>
                  <p class="text-xs text-slate-500 dark:text-slate-400">
                    Default unit: {prod.defaultUnit}
                    <%= if prod.presentation do %>
                      · {prod.presentation}
                    <% end %>
                  </p>
                </div>
                <div class="flex items-center gap-2">
                  <button
                    type="button"
                    phx-click="compare_prices"
                    phx-value-id={prod.id}
                    class="rounded-lg bg-brand-50 px-2.5 py-1 text-xs font-semibold text-brand-700 hover:bg-brand-100 dark:bg-brand-500/15 dark:text-brand-300"
                  >
                    Compare prices
                  </button>
                  <button
                    type="button"
                    phx-click="open_edit_product"
                    phx-value-id={prod.id}
                    class="rounded-lg px-2.5 py-1 text-xs font-medium text-slate-600 hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-800"
                  >
                    Edit
                  </button>
                  <button
                    type="button"
                    phx-click="delete_product"
                    phx-value-id={prod.id}
                    data-confirm="Delete this product?"
                    class="rounded-lg px-2.5 py-1 text-xs font-medium text-rose-600 hover:bg-rose-50 dark:text-rose-400 dark:hover:bg-rose-950/40"
                  >
                    Delete
                  </button>
                </div>
              </div>
            <% end %>
          </div>
        <% end %>
      <% end %>

      <!-- PRICE COMPARISON MODAL -->
      <%= if @price_comparison do %>
        <.modal_sheet
          id="price-comparison-modal"
          title={"Price comparison · #{@price_comparison.product.name}"}
          subtitle={"Normalized per #{@price_comparison.normalizedUnit} in #{@price_comparison.currency}"}
          icon={:scale}
          tone={:emerald}
          size={:xl}
        >
          <%= if @price_comparison.stores == [] do %>
            <div class="rounded-xl border border-dashed border-slate-200 bg-slate-50/70 px-6 py-10 text-center dark:border-slate-800 dark:bg-slate-950/40">
              <p class="text-sm font-medium text-slate-700 dark:text-slate-200">No price history yet</p>
              <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">
                Complete a shopping trip with prices recorded for this product to compare stores.
              </p>
            </div>
          <% else %>
            <div class="space-y-3">
              <%= for row <- @price_comparison.stores do %>
                <% cheapest? = row.store.id == @price_comparison.cheapestStoreId %>
                <div class={[
                  "rounded-xl border p-4 transition-colors",
                  cheapest? && "border-emerald-300 bg-emerald-50/60 dark:border-emerald-800 dark:bg-emerald-950/30",
                  !cheapest? && "border-slate-200 bg-slate-50/40 dark:border-slate-800 dark:bg-slate-950/30"
                ]}>
                  <div class="flex flex-wrap items-center justify-between gap-3">
                    <div>
                      <div class="flex items-center gap-2">
                        <span class="font-semibold text-slate-900 dark:text-white">{row.store.name}</span>
                        <%= if cheapest? do %>
                          <span class="rounded-full bg-emerald-600 px-2.5 py-0.5 text-[11px] font-semibold text-white">Cheapest</span>
                        <% end %>
                      </div>
                      <p class="mt-0.5 text-xs text-slate-500 dark:text-slate-400">
                        {row.observationCount} purchase(s) · Last bought {format_date(row.lastPurchasedAt)}
                      </p>
                    </div>
                    <div class="text-right tabular-nums">
                      <p class="text-base font-bold text-slate-900 dark:text-white">
                        {format_money(row.latestNormalizedPrice, @price_comparison.currency)} / {@price_comparison.normalizedUnit}
                      </p>
                      <p class="text-xs text-slate-500 dark:text-slate-400">
                        Min {format_money(row.minNormalizedPrice, @price_comparison.currency)} · Avg {format_money(row.avgNormalizedPrice, @price_comparison.currency)}
                      </p>
                    </div>
                  </div>
                </div>
              <% end %>
            </div>
          <% end %>

          <:footer>
            <button type="button" phx-click="close_modal" class={modal_cancel_button_class()}>
              Done
            </button>
          </:footer>
        </.modal_sheet>
      <% end %>

      <!-- NEW LIST MODAL -->
      <%= if @modal == :new_list do %>
        <.modal_sheet
          id="new-list-modal"
          title="New shopping list"
          subtitle="Plan a store run. Check off items as you shop to log the expense and track price history."
          icon={:cart}
          tone={:brand}
          size={:lg}
          form_submit="save_list"
        >
          <%= if @modal_error do %>
            <.modal_alert tone={:error} message={@modal_error} />
          <% end %>

          <div class="grid gap-4 sm:grid-cols-2">
            <div>
              <div class="flex h-5 items-center justify-between">
                <label for="list_store" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                  Store
                </label>
              </div>
              <select id="list_store" name="store_id" required class={modal_select_class()}>
                <%= for st <- @stores do %>
                  <option value={st.id}>{st.name}</option>
                <% end %>
              </select>
            </div>
            <div>
              <div class="flex h-5 items-center justify-between">
                <label for="list_title" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                  Title
                </label>
                <span class="text-[11px] text-slate-400">Optional</span>
              </div>
              <input
                id="list_title"
                name="title"
                type="text"
                maxlength="120"
                placeholder="e.g. Weekly groceries"
                class={modal_input_class()}
              />
            </div>
          </div>

          <div class="rounded-xl border border-slate-200/80 bg-slate-50/60 p-4 dark:border-slate-800 dark:bg-slate-950/40">
            <div class="grid gap-4 sm:grid-cols-2">
              <div>
                <div class="flex h-5 items-center justify-between">
                  <label for="list_date" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                    Shopping date
                  </label>
                </div>
                <input
                  id="list_date"
                  name="shopping_date"
                  type="date"
                  required
                  value={Date.to_iso8601(Date.utc_today())}
                  class={modal_input_class()}
                />
              </div>
              <div>
                <div class="flex h-5 items-center justify-between">
                  <label for="list_currency" class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                    Currency
                  </label>
                </div>
                <select id="list_currency" name="currency" class={modal_select_class()}>
                  <%= for curr <- supported_currencies() do %>
                    <option value={curr} selected={curr == @base_currency}>{curr}</option>
                  <% end %>
                </select>
              </div>
            </div>
          </div>

          <div>
            <p class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
              Expense category
            </p>
            <div class="mt-2 grid grid-cols-3 gap-2 sm:grid-cols-4">
              <%= for cat <- Expenses.categories() do %>
                <label class="cursor-pointer">
                  <input
                    type="radio"
                    name="category"
                    value={cat}
                    checked={cat == "groceries"}
                    class="peer sr-only"
                  />
                  <div class="flex flex-col items-center rounded-xl border border-slate-200 bg-white px-2 py-2.5 text-xs font-medium text-slate-600 transition peer-checked:border-brand-500 peer-checked:bg-brand-50 peer-checked:text-brand-700 peer-checked:ring-2 peer-checked:ring-brand-500/20 hover:bg-slate-50 dark:border-slate-800 dark:bg-slate-950/60 dark:text-slate-300 dark:peer-checked:bg-brand-500/15 dark:peer-checked:text-brand-300 dark:hover:bg-slate-800/80">
                    <span class="text-base leading-none">{category_emoji(cat)}</span>
                    <span class="mt-1.5 w-full truncate text-center">{category_label(cat)}</span>
                  </div>
                </label>
              <% end %>
            </div>
          </div>

          <div>
            <div class="flex items-center justify-between">
              <label for="list_notes" class="block text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                Notes
              </label>
              <span class="text-[11px] text-slate-400">Optional</span>
            </div>
            <textarea
              id="list_notes"
              name="notes"
              rows="2"
              maxlength="300"
              placeholder="Store reminders, coupons, or trip notes"
              class={modal_textarea_class()}
            ></textarea>
          </div>

          <:footer>
            <button type="button" phx-click="close_modal" class={modal_cancel_button_class()}>
              Cancel
            </button>
            <button type="submit" class={modal_primary_button_class()}>
              Create list
            </button>
          </:footer>
        </.modal_sheet>
      <% end %>

      <!-- STORE MODAL -->
      <%= if @modal in [:new_store, :edit_store] do %>
        <.modal_sheet
          id="store-modal"
          title={if @modal == :edit_store, do: "Edit store", else: "Add store"}
          subtitle="Save stores you shop at regularly to organize lists and compare prices."
          icon={:store}
          tone={:brand}
          size={:md}
          form_submit="save_store"
        >
          <%= if @modal_error do %>
            <.modal_alert tone={:error} message={@modal_error} />
          <% end %>

          <div>
            <label for="store_name" class="block text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
              Store name
            </label>
            <input
              id="store_name"
              name="name"
              type="text"
              required
              maxlength="80"
              placeholder="e.g. Trader Joe's, Consum, Mercadona"
              value={if @editing, do: @editing.name, else: ""}
              class={modal_input_class()}
            />
          </div>

          <div>
            <div class="flex items-center justify-between">
              <label for="store_address" class="block text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                Address
              </label>
              <span class="text-[11px] text-slate-400">Optional</span>
            </div>
            <input
              id="store_address"
              name="address"
              type="text"
              maxlength="300"
              placeholder="Street, city, or neighborhood"
              value={if @editing, do: @editing.address || "", else: ""}
              class={modal_input_class()}
            />
          </div>

          <div class="rounded-xl border border-slate-200/80 bg-slate-50/60 p-4 dark:border-slate-800 dark:bg-slate-950/40">
            <div class="flex items-center justify-between">
              <p class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                Map coordinates
              </p>
              <span class="text-[11px] text-slate-400">Optional</span>
            </div>
            <div class="mt-2.5 grid gap-3 sm:grid-cols-2">
              <div>
                <label for="store_lat" class="block text-xs font-medium text-slate-600 dark:text-slate-300">Latitude</label>
                <input
                  id="store_lat"
                  name="latitude"
                  type="number"
                  step="any"
                  placeholder="e.g. 40.4168"
                  value={if @editing && @editing.latitude, do: @editing.latitude, else: ""}
                  class={modal_input_class()}
                />
              </div>
              <div>
                <label for="store_lon" class="block text-xs font-medium text-slate-600 dark:text-slate-300">Longitude</label>
                <input
                  id="store_lon"
                  name="longitude"
                  type="number"
                  step="any"
                  placeholder="e.g. -3.7038"
                  value={if @editing && @editing.longitude, do: @editing.longitude, else: ""}
                  class={modal_input_class()}
                />
              </div>
            </div>
          </div>

          <:footer>
            <button type="button" phx-click="close_modal" class={modal_cancel_button_class()}>
              Cancel
            </button>
            <button type="submit" class={modal_primary_button_class()}>
              {if @modal == :edit_store, do: "Save changes", else: "Save store"}
            </button>
          </:footer>
        </.modal_sheet>
      <% end %>

      <!-- PRODUCT MODAL -->
      <%= if @modal in [:new_product, :edit_product] do %>
        <% selected_unit = if @editing, do: @editing.defaultUnit, else: "unit" %>
        <.modal_sheet
          id="product-modal"
          title={if @modal == :edit_product, do: "Edit product", else: "Add product"}
          subtitle="Reuse products across lists and compare normalized prices across stores."
          icon={:tag}
          tone={:brand}
          size={:md}
          form_submit="save_product"
        >
          <%= if @modal_error do %>
            <.modal_alert tone={:error} message={@modal_error} />
          <% end %>

          <div>
            <label for="prod_name" class="block text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
              Product name
            </label>
            <input
              id="prod_name"
              name="name"
              type="text"
              required
              maxlength="120"
              placeholder="e.g. Organic Milk, Apples"
              value={if @editing, do: @editing.name, else: ""}
              class={modal_input_class()}
            />
          </div>

          <div class="grid gap-4 sm:grid-cols-2">
            <div>
              <div class="flex items-center justify-between">
                <label for="prod_brand" class="block text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                  Brand
                </label>
                <span class="text-[11px] text-slate-400">Optional</span>
              </div>
              <input
                id="prod_brand"
                name="brand"
                type="text"
                maxlength="80"
                placeholder="e.g. Kirkland"
                value={if @editing, do: @editing.brand || "", else: ""}
                class={modal_input_class()}
              />
            </div>
            <div>
              <div class="flex items-center justify-between">
                <label for="prod_pres" class="block text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                  Presentation
                </label>
                <span class="text-[11px] text-slate-400">Optional</span>
              </div>
              <input
                id="prod_pres"
                name="presentation"
                type="text"
                maxlength="80"
                placeholder="e.g. 1L bottle"
                value={if @editing, do: @editing.presentation || "", else: ""}
                class={modal_input_class()}
              />
            </div>
          </div>

          <div>
            <p class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
              Default pricing unit
            </p>
            <div class="mt-2 grid grid-cols-3 gap-2">
              <%= for u <- Shopping.units() do %>
                <label class="cursor-pointer">
                  <input
                    type="radio"
                    name="default_unit"
                    value={u}
                    checked={u == selected_unit}
                    class="peer sr-only"
                  />
                  <div class="rounded-xl border border-slate-200 bg-white px-3 py-2 text-center text-xs font-semibold text-slate-700 transition peer-checked:border-brand-500 peer-checked:bg-brand-50 peer-checked:text-brand-700 peer-checked:ring-2 peer-checked:ring-brand-500/20 hover:bg-slate-50 dark:border-slate-800 dark:bg-slate-950/60 dark:text-slate-300 dark:peer-checked:bg-brand-500/15 dark:peer-checked:text-brand-300">
                    {u}
                  </div>
                </label>
              <% end %>
            </div>
          </div>

          <:footer>
            <button type="button" phx-click="close_modal" class={modal_cancel_button_class()}>
              Cancel
            </button>
            <button type="submit" class={modal_primary_button_class()}>
              {if @modal == :edit_product, do: "Save changes", else: "Save product"}
            </button>
          </:footer>
        </.modal_sheet>
      <% end %>
    </div>
    """
  end
end
