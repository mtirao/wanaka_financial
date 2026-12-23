defmodule PersonalFinancialWeb.ShoppingDetailLive do
  @moduledoc """
  Shopping list detail LiveView (`/shopping/:id`):
  checklist with live purchased toggling, item CRUD with automatic unit/total
  price derivation, complete/reopen trip synced with Expenses, and PubSub sync.
  """
  use PersonalFinancialWeb, :live_view

  alias PersonalFinancial.{Events, InvestorProfiles, Shopping, Validation}
  alias PersonalFinancialWeb.LiveAuth

  @impl true
  def mount(_params, _session, socket) do
    uid = socket.assigns.current_user.user_id
    if connected?(socket), do: Events.subscribe(uid)

    {:ok,
     socket
     |> assign(:current_path, "/shopping")
     |> assign(:modal, nil)
     |> assign(:editing_item, nil)
     |> assign(:share_url, nil)
     |> assign(:modal_error, nil)
     |> assign(:gate_error, false)}
  end

  @impl true
  def handle_params(%{"id" => raw_id}, _uri, socket) do
    case Validation.parse_uuid(raw_id) do
      {:ok, list_id} ->
        case load_list(socket, list_id) do
          {:ok, loaded} -> {:noreply, loaded}
          :not_found -> {:noreply, socket |> put_flash(:error, "Shopping list not found.") |> push_navigate(to: "/shopping")}
        end

      _ ->
        {:noreply, socket |> put_flash(:error, "Invalid shopping list id.") |> push_navigate(to: "/shopping")}
    end
  end

  @impl true
  def handle_info({:user_event, event}, socket)
      when event in [:shopping_changed, :investor_profile_changed] do
    case load_list(socket, socket.assigns.list.id) do
      {:ok, loaded} -> {:noreply, loaded}
      :not_found -> {:noreply, push_navigate(socket, to: "/shopping")}
    end
  end

  def handle_info({:user_event, _}, socket), do: {:noreply, socket}

  @impl true
  def handle_event("open_add_item", _params, socket) do
    with_standing(socket, fn s ->
      assign(s, modal: :add_item, editing_item: nil, modal_error: nil, gate_error: false)
    end)
  end

  def handle_event("open_edit_item", %{"id" => item_id}, socket) do
    with_standing(socket, fn s ->
      case Enum.find(s.assigns.list.items, &(&1.id == item_id)) do
        nil -> put_flash(s, :error, "Item not found.")
        it -> assign(s, modal: :edit_item, editing_item: it, modal_error: nil, gate_error: false)
      end
    end)
  end

  def handle_event("close_modal", _params, socket) do
    {:noreply, assign(socket, modal: nil, editing_item: nil, modal_error: nil, gate_error: false)}
  end

  def handle_event("toggle_purchased", %{"id" => item_id}, socket) do
    with_standing(socket, fn s ->
      uid = s.assigns.current_user.user_id
      list_id = s.assigns.list.id

      case Enum.find(s.assigns.list.items, &(&1.id == item_id)) do
        nil ->
          s

        item ->
          case Shopping.patch_item(uid, list_id, item_id, %{"purchased" => !item.purchased}) do
            {:ok, _} ->
              {:ok, reloaded} = load_list(s, list_id)
              reloaded

            err ->
              put_flash(s, :error, format_err(err))
          end
      end
    end)
  end

  def handle_event("save_item", params, socket) do
    with_standing(socket, fn s ->
      uid = s.assigns.current_user.user_id
      list_id = s.assigns.list.id

      with {:ok, qty} <- parse_req_float(params["quantity"], "Quantity"),
           {:ok, up} <- parse_opt_float(params["unit_price"], "Unit price"),
           {:ok, tp} <- parse_opt_float(params["total_price"], "Total price") do
        purchased? = params["purchased"] in ["true", "on", "1", true]

        res =
          case s.assigns.modal do
            :edit_item ->
              Shopping.update_item(uid, list_id, s.assigns.editing_item.id, %{
                "unit" => params["unit"] || s.assigns.editing_item.unit,
                "quantity" => qty,
                "unitPrice" => up,
                "totalPrice" => tp,
                "purchased" => purchased?,
                "notes" => blank_to_nil(params["notes"])
              })

            _ ->
              Shopping.create_item(uid, list_id, %{
                "productId" => params["product_id"] || "",
                "unit" => blank_to_nil(params["unit"]),
                "quantity" => qty,
                "unitPrice" => up,
                "totalPrice" => tp,
                "purchased" => purchased?,
                "notes" => blank_to_nil(params["notes"])
              })
          end

        case res do
          {:ok, _} ->
            {:ok, reloaded} = load_list(s, list_id)

            reloaded
            |> assign(modal: nil, editing_item: nil, modal_error: nil)
            |> put_flash(:info, if(s.assigns.modal == :edit_item, do: "Item updated.", else: "Item added."))

          err ->
            assign(s, :modal_error, format_err(err))
        end
      else
        {:error, msg} -> assign(s, :modal_error, msg)
      end
    end)
  end

  def handle_event("delete_item", %{"id" => item_id}, socket) do
    uid = socket.assigns.current_user.user_id
    list_id = socket.assigns.list.id

    case Shopping.delete_item(uid, list_id, item_id) do
      :ok ->
        {:ok, reloaded} = load_list(socket, list_id)
        {:noreply, put_flash(reloaded, :info, "Item removed.")}

      err ->
        {:noreply, put_flash(socket, :error, format_err(err))}
    end
  end

  def handle_event("complete_list", _params, socket) do
    with_standing(socket, fn s ->
      uid = s.assigns.current_user.user_id
      list_id = s.assigns.list.id

      case Shopping.complete_shopping_list(uid, list_id) do
        {:ok, _} ->
          {:ok, reloaded} = load_list(s, list_id)
          put_flash(reloaded, :info, "Shopping trip completed and synced to Expenses.")

        err ->
          put_flash(s, :error, format_err(err))
      end
    end)
  end

  def handle_event("reopen_list", _params, socket) do
    with_standing(socket, fn s ->
      uid = s.assigns.current_user.user_id
      list_id = s.assigns.list.id

      case Shopping.reopen_shopping_list(uid, list_id) do
        {:ok, _} ->
          {:ok, reloaded} = load_list(s, list_id)
          put_flash(reloaded, :info, "Shopping list reopened.")

        err ->
          put_flash(s, :error, format_err(err))
      end
    end)
  end

  def handle_event("open_share", _params, socket) do
    uid = socket.assigns.current_user.user_id
    list_id = socket.assigns.list.id

    case Shopping.share_shopping_list(uid, list_id) do
      {:ok, share_info} ->
        {:ok, reloaded} = load_list(socket, list_id)
        share_url = PersonalFinancialWeb.Endpoint.url() <> "/shared/shopping/" <> share_info.shareToken

        {:noreply,
         reloaded
         |> assign(:modal, :share)
         |> assign(:share_url, share_url)
         |> assign(:modal_error, nil)}

      err ->
        {:noreply, put_flash(socket, :error, format_err(err))}
    end
  end

  def handle_event("revoke_share", _params, socket) do
    uid = socket.assigns.current_user.user_id
    list_id = socket.assigns.list.id

    case Shopping.revoke_shopping_list_share(uid, list_id) do
      :ok ->
        {:ok, reloaded} = load_list(socket, list_id)

        {:noreply,
         reloaded
         |> assign(:modal, nil)
         |> assign(:share_url, nil)
         |> put_flash(:info, "Shared link revoked.")}

      err ->
        {:noreply, assign(socket, :modal_error, format_err(err))}
    end
  end

  def handle_event("duplicate_list", _params, socket) do
    with_standing(socket, fn s ->
      uid = s.assigns.current_user.user_id
      list_id = s.assigns.list.id

      case Shopping.duplicate_shopping_list(uid, list_id) do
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

  def handle_event("delete_list", %{"delete_expense" => del_exp}, socket) do
    uid = socket.assigns.current_user.user_id
    list_id = socket.assigns.list.id

    case Shopping.delete_shopping_list(uid, list_id, del_exp == "true") do
      :ok ->
        {:noreply, socket |> put_flash(:info, "Shopping list deleted.") |> push_navigate(to: "/shopping")}

      err ->
        {:noreply, put_flash(socket, :error, format_err(err))}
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

  defp load_list(socket, list_id) do
    uid = socket.assigns.current_user.user_id

    case Shopping.get_shopping_list(uid, list_id) do
      {:ok, detail} ->
        {:ok,
         socket
         |> assign(:list, detail)
         |> assign(:products, Shopping.list_products(uid))
         |> assign(:page_title, "#{detail.title || detail.store.name} · Wanaka")
         |> assign(:investor_standing, LiveAuth.compute_ui_standing(uid))}

      _ ->
        :not_found
    end
  end

  defp parse_req_float(raw, label) when is_binary(raw) do
    case Float.parse(String.trim(raw)) do
      {n, ""} when n > 0 -> {:ok, n}
      _ -> {:error, "#{label} must be a positive number."}
    end
  end

  defp parse_req_float(_, label), do: {:error, "#{label} is required."}

  defp parse_opt_float(nil, _label), do: {:ok, nil}

  defp parse_opt_float(raw, label) when is_binary(raw) do
    case String.trim(raw) do
      "" ->
        {:ok, nil}

      t ->
        case Float.parse(t) do
          {n, ""} when n >= 0 -> {:ok, n}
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

  defp num_str(nil), do: ""
  defp num_str(v), do: :erlang.float_to_binary(to_float(v), [:compact, decimals: 4])

  defp format_err({:error, :validation, fields}),
    do: Enum.map_join(fields, " · ", fn {k, v} -> "#{k}: #{v}" end)

  defp format_err({:error, :bad_request, msg}), do: msg
  defp format_err({:error, _, _, msg}), do: msg
  defp format_err(_), do: "Operation failed."

  @impl true
  def render(assigns) do
    ~H"""
    <div class="space-y-6">
      <div class="flex flex-wrap items-start justify-between gap-4">
        <div>
          <.link navigate="/shopping" class="text-xs font-medium text-brand-600 hover:underline dark:text-brand-400">
            ← Back to Shopping
          </.link>
          <div class="mt-1 flex flex-wrap items-center gap-2.5">
            <h1 class="text-2xl font-bold tracking-tight text-slate-900 dark:text-white">
              {@list.title || @list.store.name}
            </h1>
            <span class={[
              "rounded-full px-2.5 py-0.5 text-xs font-semibold",
              @list.status == "completed" && "bg-emerald-50 text-emerald-700 dark:bg-emerald-950/60 dark:text-emerald-300",
              @list.status != "completed" && "bg-amber-50 text-amber-700 dark:bg-amber-950/60 dark:text-amber-300"
            ]}>
              {String.capitalize(@list.status)}
            </span>
            <%= if @list.shareToken do %>
              <span class="rounded-full bg-sky-50 px-2.5 py-0.5 text-xs font-semibold text-sky-700 dark:bg-sky-950/60 dark:text-sky-300">
                Shared
              </span>
            <% end %>
          </div>
          <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">
            {@list.store.name} · {format_date(@list.shoppingDate)} · {category_label(@list.category)}
            <%= if @list.expenseId do %>
              · <.link navigate="/expenses" class="font-medium text-brand-600 hover:underline dark:text-brand-400">Synced to Expenses</.link>
            <% end %>
          </p>
        </div>

        <div class="flex flex-wrap items-center gap-2">
          <button
            type="button"
            phx-click="open_add_item"
            class="rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white hover:bg-brand-700"
          >
            + Add item
          </button>

          <%= if @list.status == "open" do %>
            <button
              type="button"
              phx-click="complete_list"
              class="rounded-xl bg-emerald-600 px-4 py-2 text-sm font-semibold text-white hover:bg-emerald-700"
            >
              Complete trip
            </button>
          <% else %>
            <button
              type="button"
              phx-click="reopen_list"
              class="rounded-xl border border-slate-300 px-3.5 py-2 text-sm font-medium text-slate-700 hover:bg-slate-50 dark:border-slate-700 dark:text-slate-200 dark:hover:bg-slate-800"
            >
              Reopen
            </button>
          <% end %>

          <button
            type="button"
            phx-click="open_share"
            class="inline-flex items-center gap-1.5 rounded-xl border border-slate-300 px-3.5 py-2 text-sm font-medium text-slate-700 hover:bg-slate-50 dark:border-slate-700 dark:text-slate-200 dark:hover:bg-slate-800"
          >
            <svg class="size-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
              <circle cx="18" cy="5" r="3" />
              <circle cx="6" cy="12" r="3" />
              <circle cx="18" cy="19" r="3" />
              <line x1="8.59" y1="13.51" x2="15.42" y2="17.49" />
              <line x1="15.41" y1="6.51" x2="8.59" y2="10.49" />
            </svg>
            <span>{if @list.shareToken, do: "Shared link", else: "Share"}</span>
          </button>

          <button
            type="button"
            phx-click="duplicate_list"
            class="inline-flex items-center gap-1.5 rounded-xl border border-slate-300 px-3.5 py-2 text-sm font-medium text-slate-700 hover:bg-slate-50 dark:border-slate-700 dark:text-slate-200 dark:hover:bg-slate-800"
          >
            <svg class="size-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
              <rect width="14" height="14" x="8" y="8" rx="2" ry="2" />
              <path d="M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2" />
            </svg>
            <span>Duplicate</span>
          </button>

          <button
            type="button"
            phx-click="delete_list"
            phx-value-delete_expense="false"
            data-confirm="Delete this shopping list?"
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
              Complete or review your annual investor profile before editing this shopping list.
            </p>
            <.link navigate="/investor-profile?assess=1" class="rounded-xl bg-amber-600 px-4 py-2 text-xs font-semibold text-white hover:bg-amber-700">
              Complete investor profile
            </.link>
          </div>
        </div>
      <% end %>

      <!-- Summary bar -->
      <div class="grid gap-4 sm:grid-cols-3">
        <div class="rounded-2xl border border-slate-200 bg-white p-5 shadow-xs dark:border-slate-800 dark:bg-slate-900">
          <p class="text-xs font-semibold uppercase tracking-wider text-slate-400">Purchased total</p>
          <p class="mt-1.5 text-2xl font-bold text-slate-900 dark:text-white">
            {format_money(@list.totalAmount, @list.currency)}
          </p>
        </div>
        <div class="rounded-2xl border border-slate-200 bg-white p-5 shadow-xs dark:border-slate-800 dark:bg-slate-900">
          <p class="text-xs font-semibold uppercase tracking-wider text-slate-400">Progress</p>
          <p class="mt-1.5 text-2xl font-bold text-slate-900 dark:text-white">
            {@list.purchasedCount} / {@list.itemCount} items
          </p>
        </div>
        <div class="rounded-2xl border border-slate-200 bg-white p-5 shadow-xs dark:border-slate-800 dark:bg-slate-900">
          <p class="text-xs font-semibold uppercase tracking-wider text-slate-400">Currency</p>
          <p class="mt-1.5 text-2xl font-bold text-slate-900 dark:text-white">{@list.currency}</p>
        </div>
      </div>

      <!-- Items checklist -->
      <div class="overflow-hidden rounded-2xl border border-slate-200 bg-white shadow-xs dark:border-slate-800 dark:bg-slate-900">
        <%= if @list.items == [] do %>
          <div class="p-10 text-center">
            <p class="text-sm text-slate-500 dark:text-slate-400">No items in this shopping list yet.</p>
            <button
              type="button"
              phx-click="open_add_item"
              class="mt-4 rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white hover:bg-brand-700"
            >
              Add first item
            </button>
          </div>
        <% else %>
          <div class="divide-y divide-slate-200 dark:divide-slate-800">
            <%= for item <- @list.items do %>
              <div class="flex flex-wrap items-center justify-between gap-4 px-5 py-3.5">
                <div class="flex items-center gap-3">
                  <button
                    type="button"
                    phx-click="toggle_purchased"
                    phx-value-id={item.id}
                    aria-label={if item.purchased, do: "Mark unpurchased", else: "Mark purchased"}
                    class={[
                      "flex size-6 items-center justify-center rounded-lg border text-xs font-bold transition-colors",
                      item.purchased && "border-brand-600 bg-brand-600 text-white",
                      !item.purchased && "border-slate-300 bg-white text-transparent hover:border-brand-500 dark:border-slate-700 dark:bg-slate-950"
                    ]}
                  >
                    ✓
                  </button>
                  <div>
                    <p class={[
                      "text-sm font-semibold",
                      item.purchased && "text-slate-400 line-through",
                      !item.purchased && "text-slate-900 dark:text-white"
                    ]}>
                      {item.product.name}
                      <%= if item.product.brand do %>
                        <span class="font-normal text-slate-500">· {item.product.brand}</span>
                      <% end %>
                    </p>
                    <p class="text-xs text-slate-500 dark:text-slate-400">
                      {num_str(item.quantity)} {item.unit}
                      <%= if item.unitPrice do %>
                        · {format_money(item.unitPrice, @list.currency)}/{item.unit}
                      <% end %>
                      <%= if item.notes do %>
                        · {item.notes}
                      <% end %>
                    </p>
                  </div>
                </div>

                <div class="flex items-center gap-3">
                  <span class="text-sm font-semibold text-slate-900 dark:text-white">
                    {if item.totalPrice, do: format_money(item.totalPrice, @list.currency), else: "—"}
                  </span>
                  <button
                    type="button"
                    phx-click="open_edit_item"
                    phx-value-id={item.id}
                    class="rounded-lg px-2 py-1 text-xs font-medium text-slate-500 hover:bg-slate-100 dark:text-slate-400 dark:hover:bg-slate-800"
                  >
                    Edit
                  </button>
                  <button
                    type="button"
                    phx-click="delete_item"
                    phx-value-id={item.id}
                    class="rounded-lg px-2 py-1 text-xs font-medium text-rose-600 hover:bg-rose-50 dark:text-rose-400 dark:hover:bg-rose-950/40"
                  >
                    Remove
                  </button>
                </div>
              </div>
            <% end %>
          </div>
        <% end %>
      </div>

      <!-- SHARE LIST MODAL -->
      <%= if @modal == :share do %>
        <.modal_sheet
          id="share-list-modal"
          title="Share shopping list"
          subtitle="Send this link to anyone — even without a Wanaka account."
          icon={:share}
          tone={:sky}
          size={:md}
        >
          <%= if @modal_error do %>
            <.modal_alert tone={:error} message={@modal_error} />
          <% end %>

          <div>
            <label for="share_link_input" class="block text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
              Shareable link
            </label>
            <div class="mt-1.5 flex items-center gap-2">
              <input
                id="share_link_input"
                type="text"
                readonly
                value={@share_url}
                class="block h-11 min-w-0 flex-1 rounded-xl border border-slate-300/90 bg-slate-50 px-3.5 text-sm text-slate-800 dark:border-slate-700 dark:bg-slate-950 dark:text-slate-200"
              />
              <button
                id="copy-share-link-btn"
                type="button"
                phx-hook="CopyButton"
                data-copy-text={@share_url}
                data-copy-target="share_link_input"
                class="inline-flex h-11 shrink-0 items-center justify-center rounded-xl bg-brand-600 px-4 text-sm font-semibold text-white transition hover:bg-brand-700"
              >
                <span data-copy-label>Copy link</span>
              </button>
            </div>
          </div>

          <div class="rounded-xl border border-slate-200/80 bg-slate-50/70 p-4 text-xs leading-relaxed text-slate-600 dark:border-slate-800 dark:bg-slate-950/40 dark:text-slate-300">
            <p class="font-semibold text-slate-800 dark:text-white">What recipients can do</p>
            <ul class="mt-1.5 space-y-1">
              <li>• Mark items as bought or unbought and update prices</li>
              <li>• Changes sync live while the list is open</li>
              <li>• Opens automatically in the Wanaka iOS / Android app if installed</li>
              <li>• Cannot add, delete, or edit list details or view your other data</li>
            </ul>
          </div>

          <:footer>
            <button
              type="button"
              phx-click="revoke_share"
              data-confirm="Stop sharing this list? Existing links will stop working."
              class="mr-auto rounded-xl border border-rose-200 px-3.5 py-2 text-sm font-medium text-rose-600 transition hover:bg-rose-50 dark:border-rose-900/60 dark:text-rose-400 dark:hover:bg-rose-950/40"
            >
              Stop sharing
            </button>
            <a
              href={@share_url}
              target="_blank"
              rel="noopener noreferrer"
              class={modal_cancel_button_class()}
            >
              Open link
            </a>
            <button type="button" phx-click="close_modal" class={modal_primary_button_class()}>
              Done
            </button>
          </:footer>
        </.modal_sheet>
      <% end %>

      <!-- ADD / EDIT ITEM MODAL -->
      <%= if @modal in [:add_item, :edit_item] do %>
        <% selected_unit = if @editing_item, do: @editing_item.unit, else: "unit" %>
        <.modal_sheet
          id="shopping-item-modal"
          title={if @modal == :edit_item, do: "Edit item", else: "Add item"}
          subtitle={
            if @modal == :edit_item && @editing_item do
              "Update quantity, pricing unit, or recorded price for #{@editing_item.product.name}."
            else
              "Pick a product, set quantity or weight, and optionally record the price you paid."
            end
          }
          icon={:cart}
          tone={:brand}
          size={:md}
          form_submit="save_item"
        >
          <%= if @modal_error do %>
            <.modal_alert tone={:error} message={@modal_error} />
          <% end %>

          <%= if @modal == :add_item do %>
            <div>
              <label for="item_product" class="block text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                Product
              </label>
              <select id="item_product" name="product_id" required class={modal_select_class()}>
                <%= for prod <- @products do %>
                  <option value={prod.id}>{prod.name}{if prod.brand, do: " (#{prod.brand})", else: ""}</option>
                <% end %>
              </select>
            </div>
          <% end %>

          <div>
            <p class="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
              Pricing unit
            </p>
            <div class="mt-2 grid grid-cols-3 gap-2">
              <%= for u <- Shopping.units() do %>
                <label class="cursor-pointer">
                  <input
                    type="radio"
                    name="unit"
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

          <div class="rounded-xl border border-slate-200/80 bg-slate-50/60 p-4 dark:border-slate-800 dark:bg-slate-950/40">
            <div class="grid gap-3 sm:grid-cols-3">
              <div>
                <label for="item_qty" class="block text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                  Quantity
                </label>
                <input
                  id="item_qty"
                  name="quantity"
                  type="number"
                  step="any"
                  min="0.001"
                  required
                  value={if @editing_item, do: num_str(@editing_item.quantity), else: "1"}
                  class={modal_input_class()}
                />
              </div>
              <div>
                <label for="item_up" class="block text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                  Unit price
                </label>
                <input
                  id="item_up"
                  name="unit_price"
                  type="number"
                  step="any"
                  min="0"
                  placeholder="Optional"
                  value={if @editing_item, do: num_str(@editing_item.unitPrice), else: ""}
                  class={modal_input_class()}
                />
              </div>
              <div>
                <label for="item_tp" class="block text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                  Total price
                </label>
                <input
                  id="item_tp"
                  name="total_price"
                  type="number"
                  step="any"
                  min="0"
                  placeholder="Optional"
                  value={if @editing_item, do: num_str(@editing_item.totalPrice), else: ""}
                  class={modal_input_class()}
                />
              </div>
            </div>
          </div>

          <label class="flex cursor-pointer items-center justify-between gap-3 rounded-xl border border-slate-200 bg-white px-4 py-3 transition hover:bg-slate-50 dark:border-slate-800 dark:bg-slate-950/50 dark:hover:bg-slate-800/60">
            <div>
              <p class="text-sm font-medium text-slate-900 dark:text-white">Mark as purchased</p>
              <p class="text-xs text-slate-500 dark:text-slate-400">Include this item in your trip subtotal right away.</p>
            </div>
            <input
              type="checkbox"
              name="purchased"
              value="true"
              checked={if @editing_item, do: @editing_item.purchased, else: false}
              class="size-4 rounded border-slate-300 text-brand-600 focus:ring-brand-500"
            />
          </label>

          <div>
            <div class="flex items-center justify-between">
              <label for="item_notes" class="block text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                Notes
              </label>
              <span class="text-[11px] text-slate-400">Optional</span>
            </div>
            <input
              id="item_notes"
              name="notes"
              type="text"
              maxlength="200"
              placeholder="e.g. Organic, on sale, ripe"
              value={if @editing_item, do: @editing_item.notes || "", else: ""}
              class={modal_input_class()}
            />
          </div>

          <:footer>
            <button type="button" phx-click="close_modal" class={modal_cancel_button_class()}>
              Cancel
            </button>
            <button type="submit" class={modal_primary_button_class()}>
              {if @modal == :edit_item, do: "Save changes", else: "Add item"}
            </button>
          </:footer>
        </.modal_sheet>
      <% end %>
    </div>
    """
  end
end
