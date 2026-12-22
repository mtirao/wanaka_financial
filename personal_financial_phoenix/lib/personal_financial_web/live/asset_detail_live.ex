defmodule PersonalFinancialWeb.AssetDetailLive do
  @moduledoc """
  Holding detail LiveView (`/assets/:id` and `/debts/:id`):
  current valuation summary (with equity total position value when shares are
  tracked), valuation history SVG line chart, valuation CRUD (preserving the
  `409 LAST_VALUATION` invariant), holding edit/delete, and live Yahoo Finance
  / market-data Equity Insights modal with one-click valuation update.
  """
  use PersonalFinancialWeb, :live_view

  alias PersonalFinancial.{Events, Fx, Holdings, InvestorProfiles, Preferences, Validation}
  alias PersonalFinancial.Equities.Service, as: EquityService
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
     |> assign(:edit_category, nil)
     |> assign(:val_prefill_value, nil)
     |> assign(:val_prefill_note, nil)
     |> assign(:quote_loading, false)
     |> assign(:quote_error, nil)
     |> assign(:insight_loading, false)
     |> assign(:insight_data, nil)
     |> assign(:insight_error, nil)
     |> assign(:insight_saved_today, false)}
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

  def handle_info({:fetch_equity_insight, ai?}, socket) do
    uid = socket.assigns.current_user.user_id
    raw_name = socket.assigns.asset.name

    case EquityService.normalize_ticker(raw_name) do
      {:error, msg} ->
        {:noreply, assign(socket, insight_loading: false, insight_error: msg)}

      {:ok, ticker} ->
        case EquityService.analyze_tickers_for_user(uid, ai?, [ticker]) do
          {:ok, [insight | _]} ->
            {:noreply,
             assign(socket,
               insight_loading: false,
               insight_data: insight,
               insight_error: nil
             )}

          {:ok, []} ->
            {:noreply,
             assign(socket,
               insight_loading: false,
               insight_error: "No market data found for #{ticker}. Make sure the asset name is a valid Yahoo Finance ticker symbol (e.g. AAPL, VOO, BBVA.MC)."
             )}

          {:error, {:quota_exceeded, retry, _, _}} ->
            # Fall back automatically to technical-only quote without AI when AI quota is reached
            if ai? do
              send(self(), {:fetch_equity_insight, false})
              {:noreply, socket}
            else
              {:noreply, assign(socket, insight_loading: false, insight_error: "Quota reached. Try again in #{retry}s.")}
            end

          {:error, {:market_data_unavailable, _, reason}} ->
            {:noreply,
             assign(socket,
               insight_loading: false,
               insight_error: "Market data is temporarily unavailable (#{reason || "please try again shortly"})."
             )}
        end
    end
  end

  def handle_info({:fetch_quote_for_val}, socket) do
    uid = socket.assigns.current_user.user_id
    raw_name = socket.assigns.asset.name

    case EquityService.normalize_ticker(raw_name) do
      {:error, msg} ->
        {:noreply, assign(socket, quote_loading: false, quote_error: msg)}

      {:ok, ticker} ->
        case EquityService.analyze_tickers_for_user(uid, false, [ticker]) do
          {:ok, [insight | _]} ->
            px = Float.round(insight.indicators.close * 1.0, 2)

            {:noreply,
             assign(socket,
               quote_loading: false,
               quote_error: nil,
               val_prefill_value: :erlang.float_to_binary(px, decimals: 2),
               val_prefill_note: "Market close (#{insight.ticker} · #{insight.signal})"
             )}

          {:ok, []} ->
            {:noreply, assign(socket, quote_loading: false, quote_error: "No market data found for #{ticker}.")}

          {:error, {:market_data_unavailable, _, reason}} ->
            {:noreply, assign(socket, quote_loading: false, quote_error: "Market data unavailable (#{reason || "try again"}).")}

          {:error, _} ->
            {:noreply, assign(socket, quote_loading: false, quote_error: "Could not fetch quote for #{ticker}.")}
        end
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
  def handle_event("open_insights", _params, socket) do
    send(self(), {:fetch_equity_insight, true})

    {:noreply,
     assign(socket,
       modal: :insights,
       insight_loading: true,
       insight_data: nil,
       insight_error: nil,
       insight_saved_today: false,
       modal_error: nil,
       gate_error: false
     )}
  end

  def handle_event("refresh_insights", _params, socket) do
    send(self(), {:fetch_equity_insight, true})

    {:noreply,
     assign(socket,
       insight_loading: true,
       insight_data: nil,
       insight_error: nil,
       insight_saved_today: false
     )}
  end

  def handle_event("apply_market_close", _params, socket) do
    with_standing(socket, fn s ->
      case s.assigns.insight_data do
        nil ->
          s

        data ->
          uid = s.assigns.current_user.user_id
          asset = s.assigns.asset
          rounded = Float.round(data.indicators.close * 1.0, 2)

          payload = %{
            "value" => rounded,
            "valuedAt" => Date.to_iso8601(Date.utc_today()),
            "note" => "Market close (#{data.ticker} · #{data.signal})"
          }

          case Holdings.create_valuation(uid, asset.id, payload) do
            {:ok, _} ->
              {:ok, reloaded} = load_detail(s, asset.id)

              reloaded
              |> assign(insight_saved_today: true, modal_error: nil)
              |> put_flash(:info, "Updated #{asset.name} valuation to #{format_money(rounded, asset.currency)}.")

            {:error, :validation, fields} ->
              assign(s, :modal_error, format_validation(fields))

            {:error, :bad_request, msg} ->
              assign(s, :modal_error, msg)

            {:error, _, _, msg} ->
              assign(s, :modal_error, msg)
          end
      end
    end)
  end

  def handle_event("open_add_val", _params, socket) do
    with_standing(socket, fn s ->
      assign(s,
        modal: :add_val,
        editing_val: nil,
        modal_error: nil,
        gate_error: false,
        val_prefill_value: nil,
        val_prefill_note: nil,
        quote_loading: false,
        quote_error: nil
      )
    end)
  end

  def handle_event("fetch_quote_for_val", _params, socket) do
    send(self(), {:fetch_quote_for_val})
    {:noreply, assign(socket, quote_loading: true, quote_error: nil)}
  end

  def handle_event("open_edit_val", %{"id" => val_id}, socket) do
    with_standing(socket, fn s ->
      case Enum.find(s.assigns.valuations, &(&1.id == val_id)) do
        nil ->
          put_flash(s, :error, "Valuation not found.")

        val ->
          assign(s,
            modal: :edit_val,
            editing_val: val,
            modal_error: nil,
            gate_error: false,
            val_prefill_value: nil,
            val_prefill_note: nil,
            quote_loading: false,
            quote_error: nil
          )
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
    {:noreply,
     assign(socket,
       modal: nil,
       editing_val: nil,
       modal_error: nil,
       gate_error: false,
       quote_loading: false,
       quote_error: nil,
       val_prefill_value: nil,
       val_prefill_note: nil
     )}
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
              |> assign(modal: nil, modal_error: nil, val_prefill_value: nil, val_prefill_note: nil)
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
      unit_val = to_float(asset.currentValue)
      qty = if asset.category == "equity" and not is_nil(asset.quantity), do: to_float(asset.quantity), else: nil
      total_val = if qty, do: Float.round(unit_val * qty, 2), else: unit_val

      base_hint =
        if asset.currency != base_currency do
          fx = Fx.Cache.get_fx_rates(base_currency)

          case Fx.Math.to_base(fx, asset.currency) do
            nil -> nil
            factor -> Float.round(total_val * factor, 2)
          end
        else
          nil
        end

      chart_points =
        vals
        |> Enum.reverse()
        |> Enum.map(fn v -> %{date: v.valuedAt, value: to_float(v.value)} end)

      categories = Holdings.categories_for(asset.kind)
      is_equity? = asset.kind == "asset" and asset.category == "equity"

      {:ok,
       socket
       |> assign(:asset, asset)
       |> assign(:is_equity, is_equity?)
       |> assign(:ai_engine, EquityService.resolve_user_ai(uid))
       |> assign(:unit_value, unit_val)
       |> assign(:qty_float, qty)
       |> assign(:total_value, total_val)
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

  defp signal_badge("BUY"), do: "bg-emerald-50 text-emerald-700 ring-1 ring-inset ring-emerald-600/20 dark:bg-emerald-500/15 dark:text-emerald-300"
  defp signal_badge("SELL"), do: "bg-rose-50 text-rose-700 ring-1 ring-inset ring-rose-600/20 dark:bg-rose-500/15 dark:text-rose-300"
  defp signal_badge(_), do: "bg-amber-50 text-amber-700 ring-1 ring-inset ring-amber-600/20 dark:bg-amber-500/15 dark:text-amber-300"

  defp fmt_opt(nil, _), do: "—"
  defp fmt_opt(v, dec) when is_number(v), do: :erlang.float_to_binary(v * 1.0, decimals: dec)

  defp fmt_volume(nil), do: "—"

  defp fmt_volume(v) when is_number(v) do
    f = v * 1.0

    cond do
      f >= 1_000_000_000 -> "#{:erlang.float_to_binary(f / 1_000_000_000, decimals: 1)}B"
      f >= 1_000_000 -> "#{:erlang.float_to_binary(f / 1_000_000, decimals: 1)}M"
      f >= 1_000 -> "#{:erlang.float_to_binary(f / 1_000, decimals: 1)}K"
      true -> Integer.to_string(round(f))
    end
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
            <%= if @is_equity do %>
              <%= if @qty_float && match?({:ok, _}, EquityService.normalize_ticker(@asset.name)) do %>
                <span class="rounded-full bg-brand-50 px-2.5 py-0.5 text-xs font-medium text-brand-700 dark:bg-brand-500/15 dark:text-brand-300">
                  Auto-synced daily
                </span>
              <% else %>
                <span class="rounded-full bg-slate-100 px-2.5 py-0.5 text-xs font-medium text-slate-500 dark:bg-slate-800 dark:text-slate-400">
                  Add shares in Edit for daily auto-sync
                </span>
              <% end %>
            <% end %>
          </div>
          <%= if @asset.notes do %>
            <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">{@asset.notes}</p>
          <% end %>
        </div>

        <div class="flex flex-wrap items-center gap-2">
          <%= if @is_equity do %>
            <button
              type="button"
              phx-click="open_insights"
              class="rounded-xl border border-brand-200 bg-brand-50 px-3.5 py-2 text-sm font-semibold text-brand-700 hover:bg-brand-100 dark:border-brand-800 dark:bg-brand-500/15 dark:text-brand-300 dark:hover:bg-brand-500/25"
            >
              ✨ Equity insights
            </button>
          <% end %>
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
              {cond do
                @asset.kind != "asset" -> "Amount owed"
                @qty_float -> "Total position value"
                true -> "Current value"
              end}
            </p>
            <p class="mt-1 text-3xl font-bold tracking-tight text-slate-900 dark:text-white">
              {format_money(@total_value, @asset.currency)}
            </p>
            <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">
              <%= if @qty_float do %>
                {numeric_input_value(@asset.quantity)} shares × {format_money(@unit_value, @asset.currency)}/share ·
              <% end %>
              As of {format_date(@asset.currentValueDate)}
              <%= if @base_hint do %>
                · ≈ {format_money(@base_hint, @base_currency)}
              <% end %>
            </p>
          </div>
        </div>

        <div class="mt-6">
          <.line_chart
            points={@chart_points}
            currency={@asset.currency}
            label={"#{@asset.name} #{if @qty_float, do: "share price", else: "valuation"} history"}
          />
        </div>
      </div>

      <!-- Valuation history table -->
      <div class="overflow-hidden rounded-2xl border border-slate-200 bg-white shadow-xs dark:border-slate-800 dark:bg-slate-900">
        <div class="border-b border-slate-200 px-5 py-4 dark:border-slate-800">
          <h2 class="text-base font-semibold text-slate-900 dark:text-white">
            Valuation history ({length(@valuations)})
            <%= if @qty_float do %>
              <span class="ml-1 text-xs font-normal text-slate-400">(price per share)</span>
            <% end %>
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

      <!-- Equity Insights Modal (Yahoo Finance / TwelveData / EODHD + AI + One-Click Valuation Update) -->
      <%= if @modal == :insights do %>
        <div class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4 backdrop-blur-xs">
          <div class="max-h-[90vh] w-full max-w-2xl overflow-y-auto rounded-2xl border border-slate-200 bg-white p-6 shadow-xl dark:border-slate-800 dark:bg-slate-900">
            <div class="flex items-start justify-between gap-4">
              <div>
                <h2 class="text-lg font-semibold text-slate-900 dark:text-white">
                  {String.upcase(String.trim(@asset.name))} insights
                </h2>
                <p class="text-xs text-slate-500 dark:text-slate-400">
                  Live Yahoo Finance market close, technical indicators, AI summary, and one-click valuation update.
                </p>
              </div>
              <button type="button" phx-click="close_modal" class="rounded-lg px-2 py-1 text-sm text-slate-400 hover:bg-slate-100 dark:hover:bg-slate-800">
                ✕
              </button>
            </div>

            <%= if @insight_loading do %>
              <div role="status" aria-live="polite" class="flex flex-col items-center justify-center gap-3 py-10 text-center">
                <svg class="size-8 animate-spin text-brand-600 dark:text-brand-400" viewBox="0 0 24 24" fill="none" aria-hidden="true">
                  <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4" />
                  <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8v4a4 4 0 00-4 4H4z" />
                </svg>
                <p class="text-sm font-medium text-slate-700 dark:text-slate-200">
                  Fetching market data &amp; generating narrative via {@ai_engine.label} ({@ai_engine.model})…
                </p>
                <p class="text-xs text-slate-500 dark:text-slate-400">
                  Analyzing {String.upcase(String.trim(@asset.name))}
                </p>
              </div>
            <% end %>

            <%= if @insight_error do %>
              <div class="mt-4 rounded-xl border border-rose-200 bg-rose-50 px-4 py-3 text-sm text-rose-800 dark:border-rose-900/60 dark:bg-rose-950/40 dark:text-rose-200">
                {@insight_error}
              </div>
              <div class="mt-4 flex justify-end gap-2">
                <button type="button" phx-click="close_modal" class="rounded-xl border border-slate-300 px-4 py-2 text-sm font-medium text-slate-700 dark:border-slate-700 dark:text-slate-200">
                  Close
                </button>
                <button type="button" phx-click="refresh_insights" class="rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white hover:bg-brand-700">
                  Try again
                </button>
              </div>
            <% end %>

            <%= if data = @insight_data do %>
              <% ind = data.indicators %>
              <% close_px = Float.round(ind.close * 1.0, 2) %>
              <% pos_total = if @qty_float, do: Float.round(close_px * @qty_float, 2), else: nil %>
              <% diff = Float.round(close_px - @unit_value, 2) %>

              <div class="mt-5 space-y-5">
                <!-- Signal & Price Hero -->
                <div class="rounded-xl border border-slate-200 bg-slate-50/70 p-4 dark:border-slate-800 dark:bg-slate-950/60">
                  <div class="flex flex-wrap items-start justify-between gap-3">
                    <div>
                      <p class="text-xs font-medium uppercase tracking-wide text-slate-500 dark:text-slate-400">
                        Latest market close (per share)
                      </p>
                      <div class="mt-1 flex flex-wrap items-baseline gap-2.5">
                        <p class="text-3xl font-bold tracking-tight text-slate-900 dark:text-white">
                          {format_money(close_px, @asset.currency)}
                        </p>
                        <%= if diff != 0.0 do %>
                          <span class={[
                            "rounded-lg px-2 py-0.5 text-xs font-semibold",
                            diff > 0 && "bg-emerald-50 text-emerald-700 dark:bg-emerald-950/60 dark:text-emerald-300",
                            diff < 0 && "bg-rose-50 text-rose-700 dark:bg-rose-950/60 dark:text-rose-300"
                          ]}>
                            {if diff > 0, do: "+", else: ""}{format_money(diff, @asset.currency)} vs recorded
                          </span>
                        <% end %>
                      </div>
                      <%= if pos_total do %>
                        <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">
                          Position total ({numeric_input_value(@asset.quantity)} shares): <strong class="text-slate-800 dark:text-slate-200">{format_money(pos_total, @asset.currency)}</strong>
                        </p>
                      <% end %>
                    </div>

                    <span class={["rounded-full px-3 py-1 text-xs font-bold", signal_badge(data.signal)]}>
                      {data.emoji} {data.signal} ({if data.score > 0, do: "+#{data.score}", else: data.score})
                    </span>
                  </div>
                </div>

                <!-- AI Narrative -->
                <%= if data.aiSummary do %>
                  <div class="rounded-xl border border-brand-200/80 bg-brand-50/40 p-4 dark:border-brand-900/50 dark:bg-brand-500/10">
                    <div class="flex flex-wrap items-center justify-between gap-2">
                      <p class="text-xs font-semibold uppercase tracking-wide text-brand-700 dark:text-brand-300">
                        ✨ AI Summary · {@ai_engine.label} ({@ai_engine.model})
                      </p>
                      <.link navigate="/profile" class="text-xs font-medium text-brand-700 hover:underline dark:text-brand-300">
                        Change AI engine
                      </.link>
                    </div>
                    <p class="mt-1.5 text-sm leading-relaxed text-slate-700 dark:text-slate-200">{data.aiSummary}</p>
                  </div>
                <% else %>
                  <%= if data.aiNote do %>
                    <div class="flex flex-wrap items-center justify-between gap-2 rounded-lg bg-slate-100 px-3 py-2 text-xs text-slate-600 dark:bg-slate-800 dark:text-slate-400">
                      <span>{data.aiNote} ({@ai_engine.label})</span>
                      <.link navigate="/profile" class="font-medium text-brand-600 hover:underline dark:text-brand-400">
                        Switch AI engine
                      </.link>
                    </div>
                  <% end %>
                <% end %>

                <!-- Technical Indicators Grid -->
                <div>
                  <h3 class="mb-2 text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                    Technical indicators
                  </h3>
                  <div class="grid grid-cols-2 gap-2.5 sm:grid-cols-3">
                    <div class="rounded-lg border border-slate-200 px-3 py-2.5 dark:border-slate-800">
                      <p class="text-xs text-slate-500">RSI (14)</p>
                      <p class="mt-0.5 text-sm font-semibold text-slate-900 dark:text-white">{fmt_opt(ind.rsi, 1)}</p>
                    </div>
                    <div class="rounded-lg border border-slate-200 px-3 py-2.5 dark:border-slate-800">
                      <p class="text-xs text-slate-500">MACD histogram</p>
                      <p class="mt-0.5 text-sm font-semibold text-slate-900 dark:text-white">
                        {if is_number(ind.macdHistogram) and ind.macdHistogram > 0, do: "+", else: ""}{fmt_opt(ind.macdHistogram, 4)}
                      </p>
                    </div>
                    <div class="rounded-lg border border-slate-200 px-3 py-2.5 dark:border-slate-800">
                      <p class="text-xs text-slate-500">Bollinger %B</p>
                      <p class="mt-0.5 text-sm font-semibold text-slate-900 dark:text-white">{fmt_opt(ind.bbPctB, 2)}</p>
                      <%= if ind.bbLower && ind.bbUpper do %>
                        <p class="mt-0.5 truncate text-[11px] text-slate-400">
                          {format_money(Float.round(ind.bbLower * 1.0, 2), @asset.currency)} – {format_money(Float.round(ind.bbUpper * 1.0, 2), @asset.currency)}
                        </p>
                      <% end %>
                    </div>
                    <div class="rounded-lg border border-slate-200 px-3 py-2.5 dark:border-slate-800">
                      <p class="text-xs text-slate-500">SMA-50</p>
                      <p class="mt-0.5 text-sm font-semibold text-slate-900 dark:text-white">
                        {if ind.sma50, do: format_money(Float.round(ind.sma50 * 1.0, 2), @asset.currency), else: "—"}
                      </p>
                    </div>
                    <div class="rounded-lg border border-slate-200 px-3 py-2.5 dark:border-slate-800">
                      <p class="text-xs text-slate-500">SMA-200</p>
                      <p class="mt-0.5 text-sm font-semibold text-slate-900 dark:text-white">
                        {if ind.sma200, do: format_money(Float.round(ind.sma200 * 1.0, 2), @asset.currency), else: "—"}
                      </p>
                    </div>
                    <div class="rounded-lg border border-slate-200 px-3 py-2.5 dark:border-slate-800">
                      <p class="text-xs text-slate-500">Volume</p>
                      <p class="mt-0.5 text-sm font-semibold text-slate-900 dark:text-white">{fmt_volume(ind.volume)}</p>
                      <%= if ind.volumeAvg20d do %>
                        <p class="mt-0.5 text-[11px] text-slate-400">
                          Avg {fmt_volume(ind.volumeAvg20d)}{if ind.volumeSpike, do: " · Spike", else: ""}
                        </p>
                      <% end %>
                    </div>
                  </div>
                </div>

                <!-- Signal Drivers -->
                <%= if data.reasons != [] do %>
                  <div>
                    <h3 class="mb-2 text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                      Signal drivers
                    </h3>
                    <ul class="space-y-1 text-sm text-slate-600 dark:text-slate-300">
                      <%= for reason <- data.reasons do %>
                        <li>• {reason}</li>
                      <% end %>
                    </ul>
                  </div>
                <% end %>

                <%= if @modal_error do %>
                  <div class="rounded-xl border border-rose-200 bg-rose-50 px-3.5 py-2.5 text-sm text-rose-800 dark:border-rose-900/60 dark:bg-rose-950/40 dark:text-rose-200">
                    {@modal_error}
                  </div>
                <% end %>

                <%= if @insight_saved_today do %>
                  <div class="rounded-xl border border-emerald-200 bg-emerald-50 px-3.5 py-2.5 text-sm font-medium text-emerald-700 dark:border-emerald-500/30 dark:bg-emerald-500/15 dark:text-emerald-300">
                    ✓ Updated {@asset.name} share price to {format_money(close_px, @asset.currency)} for today.
                  </div>
                <% end %>

                <p class="text-xs text-slate-400">
                  Technical indicators, signals, and AI summaries are for informational purposes only and do not constitute financial, investment, or tax advice.
                </p>

                <div class="flex flex-wrap justify-end gap-2 pt-1">
                  <button
                    type="button"
                    phx-click="refresh_insights"
                    class="rounded-xl border border-slate-300 px-4 py-2 text-sm font-medium text-slate-700 hover:bg-slate-50 dark:border-slate-700 dark:text-slate-200 dark:hover:bg-slate-800"
                  >
                    Refresh
                  </button>
                  <button
                    type="button"
                    phx-click="apply_market_close"
                    class="rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white hover:bg-brand-700"
                  >
                    Update value to {format_money(close_px, @asset.currency)}
                  </button>
                </div>
              </div>
            <% end %>
          </div>
        </div>
      <% end %>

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

            <%= if @quote_error do %>
              <div class="mt-4 rounded-xl border border-amber-200 bg-amber-50 px-3.5 py-2.5 text-sm text-amber-900 dark:border-amber-900/60 dark:bg-amber-950/40 dark:text-amber-200">
                {@quote_error}
              </div>
            <% end %>

            <form phx-submit={if @modal == :add_val, do: "save_add_val", else: "save_edit_val"} class="mt-5 space-y-4">
              <div>
                <div class="flex items-center justify-between gap-2">
                  <label for="val_value" class="block text-sm font-medium text-slate-700 dark:text-slate-300">
                    {if @is_equity && @qty_float, do: "Price per share (#{@asset.currency})", else: "Value (#{@asset.currency})"}
                  </label>
                  <%= if @modal == :add_val && @is_equity do %>
                    <button
                      type="button"
                      phx-click="fetch_quote_for_val"
                      disabled={@quote_loading}
                      class="inline-flex items-center gap-1.5 rounded-lg bg-brand-50 px-2.5 py-1 text-xs font-semibold text-brand-700 hover:bg-brand-100 disabled:opacity-50 dark:bg-brand-500/15 dark:text-brand-300"
                    >
                      <%= if @quote_loading do %>
                        <svg class="size-3 animate-spin" viewBox="0 0 24 24" fill="none" aria-hidden="true">
                          <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4" />
                          <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8v4a4 4 0 00-4 4H4z" />
                        </svg>
                        <span>Fetching…</span>
                      <% else %>
                        <span>Fetch Yahoo price</span>
                      <% end %>
                    </button>
                  <% end %>
                </div>
                <input
                  id="val_value"
                  name="value"
                  type="number"
                  step="0.01"
                  min="0"
                  required
                  value={@val_prefill_value || (if @editing_val, do: numeric_input_value(@editing_val.value), else: "")}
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
                  value={@val_prefill_note || (if @editing_val, do: @editing_val.note || "", else: "")}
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
                <label for="edit_name" class="block text-sm font-medium text-slate-700 dark:text-slate-300">
                  {if (@edit_category || @asset.category) == "equity", do: "Ticker / stock name", else: "Name"}
                </label>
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
