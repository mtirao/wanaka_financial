defmodule PersonalFinancialWeb.InvestorProfileLive do
  @moduledoc """
  Investing hub (`/investor-profile`):
  - Investor Profile assessment, risk tier, target allocation, and annual review
    status (`?assess=1` opens the questionnaire immediately).
  - Equity Technical Insights & optional Claude AI summaries for your equity
    holdings or any custom ticker (`?tab=equities`).
  """
  use PersonalFinancialWeb, :live_view

  alias PersonalFinancial.{Events, Holdings, InvestorProfiles}
  alias PersonalFinancial.Equities.Service, as: EquityService
  alias PersonalFinancialWeb.LiveAuth

  @impl true
  def mount(_params, _session, socket) do
    uid = socket.assigns.current_user.user_id
    if connected?(socket), do: Events.subscribe(uid)

    {:ok,
     socket
     |> assign(:page_title, "Investing · Wanaka")
     |> assign(:current_path, "/investor-profile")
     |> assign(:tab, "profile")
     |> assign(:assessing, false)
     |> assign(:form_error, nil)
     |> assign(:ticker_input, "")
     |> assign(:ai_enabled_toggle, false)
     |> assign(:equity_insights, [])
     |> assign(:equity_error, nil)
     |> assign(:equity_loading, false)
     |> assign(:ai_engine, EquityService.resolve_user_ai(uid))
     |> load_profile()}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    tab = if params["tab"] == "equities", do: "equities", else: "profile"
    assessing = params["assess"] in ["1", "true"] or is_nil(socket.assigns.investor_profile)

    {:noreply, assign(socket, tab: tab, assessing: assessing)}
  end

  @impl true
  def handle_info({:user_event, :investor_profile_changed}, socket) do
    {:noreply, load_profile(socket)}
  end

  def handle_info({:user_event, :preferences_changed}, socket) do
    uid = socket.assigns.current_user.user_id
    {:noreply, assign(socket, :ai_engine, EquityService.resolve_user_ai(uid))}
  end

  def handle_info({:run_analyze_ticker, ticker, ai?}, socket) do
    uid = socket.assigns.current_user.user_id

    case EquityService.analyze_tickers_for_user(uid, ai?, [ticker]) do
      {:ok, [insight | _]} ->
        existing = Enum.reject(socket.assigns.equity_insights, &(&1.ticker == insight.ticker))

        {:noreply,
         assign(socket,
           equity_insights: [insight | existing],
           equity_error: nil,
           equity_loading: false,
           ticker_input: ticker,
           ai_enabled_toggle: ai?,
           ai_engine: EquityService.resolve_user_ai(uid)
         )}

      {:ok, []} ->
        {:noreply,
         assign(socket,
           equity_loading: false,
           equity_error: "No market data returned for #{ticker}.",
           ticker_input: ticker
         )}

      {:error, {:quota_exceeded, retry, _, _}} ->
        {:noreply,
         assign(socket,
           equity_loading: false,
           equity_error: "AI quota reached. Retry in #{retry}s or turn off AI summaries."
         )}

      {:error, {:market_data_unavailable, _, reason}} ->
        {:noreply,
         assign(socket,
           equity_loading: false,
           equity_error: "Market data temporarily unavailable (#{reason || "retry shortly"})."
         )}
    end
  end

  def handle_info({:run_analyze_holdings, tickers, ai?}, socket) do
    uid = socket.assigns.current_user.user_id

    case EquityService.analyze_tickers_for_user(uid, ai?, tickers) do
      {:ok, list} when list != [] ->
        {:noreply,
         assign(socket,
           equity_insights: list,
           equity_error: nil,
           equity_loading: false,
           ai_engine: EquityService.resolve_user_ai(uid)
         )}

      {:ok, []} ->
        {:noreply,
         assign(socket,
           equity_loading: false,
           equity_error: "No market data returned for your equity holdings."
         )}

      {:error, {:quota_exceeded, retry, _, _}} ->
        {:noreply,
         assign(socket,
           equity_loading: false,
           equity_error: "AI quota reached. Retry in #{retry}s."
         )}

      {:error, {:market_data_unavailable, _, reason}} ->
        {:noreply,
         assign(socket,
           equity_loading: false,
           equity_error: "Market data temporarily unavailable (#{reason || "retry shortly"})."
         )}
    end
  end

  def handle_info({:user_event, _}, socket), do: {:noreply, socket}

  @impl true
  def handle_event("select_tab", %{"tab" => tab}, socket) when tab in ~w(profile equities) do
    {:noreply, assign(socket, :tab, tab)}
  end

  def handle_event("start_assessment", _params, socket) do
    {:noreply, assign(socket, assessing: true, form_error: nil)}
  end

  def handle_event("cancel_assessment", _params, socket) do
    {:noreply, assign(socket, assessing: false, form_error: nil)}
  end

  def handle_event("submit_assessment", params, socket) do
    uid = socket.assigns.current_user.user_id

    with {:ok, horizon} <- parse_int(params["time_horizon_years"], "Time horizon"),
         {:ok, ef_months} <- parse_int(params["emergency_fund_months"], "Emergency fund months"),
         {:ok, investable} <- parse_float(params["investable_amount"], "Investable amount"),
         {:ok, monthly} <- parse_float(params["monthly_contribution"], "Monthly contribution"),
         {:ok, max_loss} <- parse_int(params["max_acceptable_loss_pct"], "Max acceptable loss") do
      payload = %{
        "capacity" => %{
          "timeHorizonYears" => horizon,
          "emergencyFundMonths" => ef_months,
          "investableAmount" => investable,
          "monthlyContribution" => monthly,
          "currency" => params["currency"] || socket.assigns.base_currency
        },
        "tolerance" => %{
          "experienceLevel" => params["experience_level"] || "intermediate",
          "maxAcceptableLossPct" => max_loss,
          "marketDropReaction" => params["market_drop_reaction"] || "hold",
          "esgPreference" => params["esg_preference"] in ["true", "on", "1", true]
        }
      }

      case InvestorProfiles.assess(uid, payload) do
        {:ok, _dto} ->
          {:noreply,
           socket
           |> assign(assessing: false, form_error: nil)
           |> put_flash(:info, "Investor profile saved! You can now record financial updates.")
           |> load_profile()}

        {:error, :validation, fields} ->
          {:noreply, assign(socket, :form_error, Enum.map_join(fields, " · ", fn {k, v} -> "#{k}: #{v}" end))}

        {:error, :bad_request, msg} ->
          {:noreply, assign(socket, :form_error, msg)}
      end
    else
      {:error, msg} -> {:noreply, assign(socket, :form_error, msg)}
    end
  end

  def handle_event("analyze_ticker", params, socket) do
    uid = socket.assigns.current_user.user_id
    raw = params["ticker"] || ""
    ai? = params["ai"] in ["true", "on", "1", true]

    case EquityService.normalize_ticker(raw) do
      {:error, msg} ->
        {:noreply, assign(socket, equity_error: msg, ticker_input: raw, ai_enabled_toggle: ai?, equity_loading: false)}

      {:ok, ticker} ->
        ai_engine = EquityService.resolve_user_ai(uid)

        loading_msg =
          if ai? do
            "Fetching market data for #{ticker} & generating narrative via #{ai_engine.label} (#{ai_engine.model})…"
          else
            "Fetching market data & computing technical indicators for #{ticker}…"
          end

        send(self(), {:run_analyze_ticker, ticker, ai?})

        {:noreply,
         assign(socket,
           ticker_input: ticker,
           ai_enabled_toggle: ai?,
           ai_engine: ai_engine,
           equity_error: nil,
           equity_loading: loading_msg
         )}
    end
  end

  def handle_event("analyze_holdings", _params, socket) do
    uid = socket.assigns.current_user.user_id
    ai? = socket.assigns.ai_enabled_toggle

    tickers =
      uid
      |> Holdings.list_asset_rows("asset")
      |> Enum.filter(&(&1.category == "equity"))
      |> Enum.map(&(&1.name |> String.trim() |> String.upcase()))
      |> Enum.reject(&(&1 == ""))
      |> Enum.uniq()

    if tickers == [] do
      {:noreply, assign(socket, equity_error: "Add equity assets whose names are ticker symbols (e.g. AAPL, VOO) first.")}
    else
      ai_engine = EquityService.resolve_user_ai(uid)

      loading_msg =
        if ai? do
          "Analyzing #{length(tickers)} equity holding(s) with #{ai_engine.label} (#{ai_engine.model})…"
        else
          "Fetching market data for #{length(tickers)} equity holding(s)…"
        end

      send(self(), {:run_analyze_holdings, tickers, ai?})

      {:noreply,
       assign(socket,
         ai_engine: ai_engine,
         equity_error: nil,
         equity_loading: loading_msg
       )}
    end
  end

  defp load_profile(socket) do
    uid = socket.assigns.current_user.user_id

    profile =
      case InvestorProfiles.get_investor_profile(uid) do
        {:ok, dto} -> dto
        _ -> nil
      end

    socket
    |> assign(:investor_profile, profile)
    |> assign(:investor_standing, LiveAuth.compute_ui_standing(uid))
  end

  defp parse_int(raw, label) when is_binary(raw) do
    case Integer.parse(String.trim(raw)) do
      {n, ""} -> {:ok, n}
      _ -> {:error, "#{label} must be a whole number."}
    end
  end

  defp parse_int(_, label), do: {:error, "#{label} is required."}

  defp parse_float(raw, label) when is_binary(raw) do
    case Float.parse(String.trim(raw)) do
      {n, ""} -> {:ok, n}
      _ -> {:error, "#{label} must be a valid number."}
    end
  end

  defp parse_float(_, label), do: {:error, "#{label} is required."}

  defp tier_label(tier) when is_binary(tier) do
    tier |> String.replace("_", " ") |> String.split() |> Enum.map_join(" ", &String.capitalize/1)
  end

  defp signal_badge("BUY"), do: "bg-emerald-50 text-emerald-700 dark:bg-emerald-950/60 dark:text-emerald-300"
  defp signal_badge("SELL"), do: "bg-rose-50 text-rose-700 dark:bg-rose-950/60 dark:text-rose-300"
  defp signal_badge(_), do: "bg-amber-50 text-amber-700 dark:bg-amber-950/60 dark:text-amber-300"

  defp fmt_opt(nil, _), do: "—"
  defp fmt_opt(v, dec) when is_number(v), do: :erlang.float_to_binary(v * 1.0, decimals: dec)

  defp num_str(nil), do: ""
  defp num_str(v), do: :erlang.float_to_binary(to_float(v), decimals: 2)

  @impl true
  def render(assigns) do
    ~H"""
    <div class="space-y-6">
      <div class="flex flex-wrap items-center justify-between gap-4">
        <div>
          <h1 class="text-2xl font-bold tracking-tight text-slate-900 dark:text-white">Investing</h1>
          <p class="mt-0.5 text-sm text-slate-500 dark:text-slate-400">
            Investor risk assessment, target allocation, and equity technical insights.
          </p>
        </div>

        <div class="inline-flex rounded-xl border border-slate-200 bg-white p-1 shadow-xs dark:border-slate-800 dark:bg-slate-900">
          <button
            type="button"
            phx-click="select_tab"
            phx-value-tab="profile"
            class={[
              "rounded-lg px-3.5 py-1.5 text-sm font-medium",
              @tab == "profile" && "bg-brand-50 text-brand-700 dark:bg-brand-500/15 dark:text-brand-400",
              @tab != "profile" && "text-slate-600 dark:text-slate-400"
            ]}
          >
            Investor Profile
          </button>
          <button
            type="button"
            phx-click="select_tab"
            phx-value-tab="equities"
            class={[
              "rounded-lg px-3.5 py-1.5 text-sm font-medium",
              @tab == "equities" && "bg-brand-50 text-brand-700 dark:bg-brand-500/15 dark:text-brand-400",
              @tab != "equities" && "text-slate-600 dark:text-slate-400"
            ]}
          >
            Equity Insights
          </button>
        </div>
      </div>

      <!-- INVESTOR PROFILE TAB -->
      <%= if @tab == "profile" do %>
        <%= if @investor_profile && !@assessing do %>
          <% p = @investor_profile %>
          <div class="rounded-2xl border border-slate-200 bg-white p-6 shadow-xs dark:border-slate-800 dark:bg-slate-900">
            <div class="flex flex-wrap items-start justify-between gap-4">
              <div>
                <p class="text-xs font-semibold uppercase tracking-wider text-brand-600 dark:text-brand-400">Risk tier</p>
                <h2 class="mt-1 text-2xl font-bold text-slate-900 dark:text-white">{tier_label(p.riskTier)}</h2>
                <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">
                  Risk score: <strong>{p.riskScore}/100</strong>
                  (Capacity {p.capacityScore} · Tolerance {p.toleranceScore})
                  · Next annual review due {format_date(p.reviewDueAt)}
                </p>
              </div>
              <button
                type="button"
                phx-click="start_assessment"
                class="rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white hover:bg-brand-700"
              >
                Retake assessment
              </button>
            </div>

            <!-- Target Allocation Stacked Bar -->
            <div class="mt-6">
              <p class="text-xs font-semibold uppercase tracking-wider text-slate-400">Target allocation</p>
              <div class="mt-2 flex h-4 w-full overflow-hidden rounded-full bg-slate-100 dark:bg-slate-800">
                <div class="bg-brand-500" style={"width: #{p.targetAllocation.equitiesPct}%"} title={"Equities #{p.targetAllocation.equitiesPct}%"}></div>
                <div class="bg-sky-500" style={"width: #{p.targetAllocation.fixedIncomePct}%"} title={"Fixed Income #{p.targetAllocation.fixedIncomePct}%"}></div>
                <div class="bg-amber-500" style={"width: #{p.targetAllocation.alternativesPct}%"} title={"Alternatives #{p.targetAllocation.alternativesPct}%"}></div>
                <div class="bg-slate-400" style={"width: #{p.targetAllocation.cashPct}%"} title={"Cash #{p.targetAllocation.cashPct}%"}></div>
              </div>

              <div class="mt-4 grid gap-3 sm:grid-cols-4">
                <div class="rounded-xl bg-slate-50 p-3 dark:bg-slate-950">
                  <span class="text-xs text-slate-500">Equities</span>
                  <p class="mt-0.5 text-lg font-bold text-brand-600 dark:text-brand-400">{p.targetAllocation.equitiesPct}%</p>
                </div>
                <div class="rounded-xl bg-slate-50 p-3 dark:bg-slate-950">
                  <span class="text-xs text-slate-500">Fixed Income</span>
                  <p class="mt-0.5 text-lg font-bold text-sky-600 dark:text-sky-400">{p.targetAllocation.fixedIncomePct}%</p>
                </div>
                <div class="rounded-xl bg-slate-50 p-3 dark:bg-slate-950">
                  <span class="text-xs text-slate-500">Alternatives</span>
                  <p class="mt-0.5 text-lg font-bold text-amber-600 dark:text-amber-400">{p.targetAllocation.alternativesPct}%</p>
                </div>
                <div class="rounded-xl bg-slate-50 p-3 dark:bg-slate-950">
                  <span class="text-xs text-slate-500">Cash</span>
                  <p class="mt-0.5 text-lg font-bold text-slate-700 dark:text-slate-300">{p.targetAllocation.cashPct}%</p>
                </div>
              </div>
            </div>
          </div>
        <% else %>
          <div class="rounded-2xl border border-slate-200 bg-white p-6 shadow-xs dark:border-slate-800 dark:bg-slate-900">
            <div class="flex items-center justify-between">
              <div>
                <h2 class="text-lg font-semibold text-slate-900 dark:text-white">Investor Risk Assessment</h2>
                <p class="mt-0.5 text-sm text-slate-500 dark:text-slate-400">
                  Evaluates your financial capacity and emotional risk tolerance (reviewed annually).
                </p>
              </div>
              <%= if @investor_profile do %>
                <button type="button" phx-click="cancel_assessment" class="text-sm font-medium text-slate-500 hover:text-slate-800">Cancel</button>
              <% end %>
            </div>

            <%= if @form_error do %>
              <div class="mt-4 rounded-xl border border-rose-200 bg-rose-50 px-4 py-3 text-sm text-rose-800 dark:border-rose-900/60 dark:bg-rose-950/40 dark:text-rose-200">
                {@form_error}
              </div>
            <% end %>

            <form phx-submit="submit_assessment" class="mt-6 space-y-5">
              <div class="grid gap-4 sm:grid-cols-2">
                <div>
                  <label for="horizon" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Time horizon (years, 1–60)</label>
                  <input id="horizon" name="time_horizon_years" type="number" min="1" max="60" required value={if @investor_profile, do: @investor_profile.capacity.timeHorizonYears, else: 10} class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white" />
                </div>
                <div>
                  <label for="ef_months" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Emergency fund (months, 0–120)</label>
                  <input id="ef_months" name="emergency_fund_months" type="number" min="0" max="120" required value={if @investor_profile, do: @investor_profile.capacity.emergencyFundMonths, else: 6} class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white" />
                </div>
              </div>

              <div class="grid gap-4 sm:grid-cols-3">
                <div>
                  <label for="investable" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Investable amount</label>
                  <input id="investable" name="investable_amount" type="number" step="0.01" min="1" required value={if @investor_profile, do: num_str(@investor_profile.capacity.investableAmount), else: "10000"} class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white" />
                </div>
                <div>
                  <label for="monthly_contrib" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Monthly contribution</label>
                  <input id="monthly_contrib" name="monthly_contribution" type="number" step="0.01" min="0" required value={if @investor_profile, do: num_str(@investor_profile.capacity.monthlyContribution), else: "500"} class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white" />
                </div>
                <div>
                  <label for="inv_currency" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Currency</label>
                  <select id="inv_currency" name="currency" class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white">
                    <%= for curr <- supported_currencies() do %>
                      <option value={curr} selected={curr == (if @investor_profile, do: @investor_profile.capacity.currency, else: @base_currency)}>{curr}</option>
                    <% end %>
                  </select>
                </div>
              </div>

              <div class="grid gap-4 sm:grid-cols-3">
                <div>
                  <label for="exp_level" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Experience level</label>
                  <select id="exp_level" name="experience_level" class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white">
                    <%= for {val, lbl} <- [{"beginner", "Beginner"}, {"intermediate", "Intermediate"}, {"advanced", "Advanced"}] do %>
                      <option value={val} selected={val == (if @investor_profile, do: @investor_profile.tolerance.experienceLevel, else: "intermediate")}>{lbl}</option>
                    <% end %>
                  </select>
                </div>
                <div>
                  <label for="max_loss" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Max acceptable loss (%)</label>
                  <input id="max_loss" name="max_acceptable_loss_pct" type="number" min="0" max="100" required value={if @investor_profile, do: @investor_profile.tolerance.maxAcceptableLossPct, else: 20} class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white" />
                </div>
                <div>
                  <label for="drop_reaction" class="block text-sm font-medium text-slate-700 dark:text-slate-300">If market drops 20%</label>
                  <select id="drop_reaction" name="market_drop_reaction" class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white">
                    <%= for {val, lbl} <- [{"sell_everything", "Sell everything"}, {"sell_some", "Sell some"}, {"hold", "Hold steady"}, {"buy_more", "Buy more"}] do %>
                      <option value={val} selected={val == (if @investor_profile, do: @investor_profile.tolerance.marketDropReaction, else: "hold")}>{lbl}</option>
                    <% end %>
                  </select>
                </div>
              </div>

              <label class="flex items-center gap-2 text-sm text-slate-700 dark:text-slate-300">
                <input type="checkbox" name="esg_preference" value="true" checked={if @investor_profile, do: @investor_profile.tolerance.esgPreference, else: false} class="rounded border-slate-300 text-brand-600" />
                Prefer ESG / sustainable investments
              </label>

              <div class="flex justify-end">
                <button type="submit" class="rounded-xl bg-brand-600 px-5 py-2.5 text-sm font-semibold text-white hover:bg-brand-700">
                  Save investor profile
                </button>
              </div>
            </form>
          </div>
        <% end %>
      <% end %>

      <!-- EQUITY INSIGHTS TAB -->
      <%= if @tab == "equities" do %>
        <div class="rounded-2xl border border-slate-200 bg-white p-6 shadow-xs dark:border-slate-800 dark:bg-slate-900">
          <div class="flex flex-wrap items-end justify-between gap-4">
            <form phx-submit="analyze_ticker" class="flex flex-wrap items-end gap-3">
              <div>
                <label for="ticker_input" class="block text-xs font-semibold uppercase tracking-wider text-slate-400">Ticker symbol</label>
                <input
                  id="ticker_input"
                  name="ticker"
                  type="text"
                  required
                  value={@ticker_input}
                  placeholder="AAPL, VOO, MSFT..."
                  class="mt-1 w-44 rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm uppercase text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                />
              </div>
              <label class="flex items-center gap-2 pb-2 text-sm text-slate-600 dark:text-slate-300">
                <input type="checkbox" name="ai" value="true" checked={@ai_enabled_toggle} class="rounded border-slate-300 text-brand-600" />
                <span>
                  AI narrative
                  <span class="text-xs text-slate-400">
                    ({@ai_engine.label} · <.link navigate="/profile" class="text-brand-600 hover:underline dark:text-brand-400">change</.link>)
                  </span>
                </span>
              </label>
              <button
                type="submit"
                disabled={is_binary(@equity_loading)}
                class="inline-flex items-center gap-2 rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white hover:bg-brand-700 disabled:cursor-not-allowed disabled:opacity-60"
              >
                <%= if @equity_loading do %>
                  <svg class="size-4 animate-spin" viewBox="0 0 24 24" fill="none" aria-hidden="true">
                    <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4" />
                    <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8v4a4 4 0 00-4 4H4z" />
                  </svg>
                  <span>Analyzing…</span>
                <% else %>
                  <span>Analyze ticker</span>
                <% end %>
              </button>
            </form>

            <button
              type="button"
              phx-click="analyze_holdings"
              disabled={is_binary(@equity_loading)}
              class="inline-flex items-center gap-2 rounded-xl border border-slate-300 px-4 py-2 text-sm font-medium text-slate-700 hover:bg-slate-50 disabled:cursor-not-allowed disabled:opacity-60 dark:border-slate-700 dark:text-slate-200 dark:hover:bg-slate-800"
            >
              <%= if @equity_loading do %>
                <svg class="size-4 animate-spin" viewBox="0 0 24 24" fill="none" aria-hidden="true">
                  <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4" />
                  <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8v4a4 4 0 00-4 4H4z" />
                </svg>
              <% end %>
              <span>Analyze my equity holdings</span>
            </button>
          </div>

          <%= if @equity_loading do %>
            <div
              role="status"
              aria-live="polite"
              class="mt-4 flex items-center gap-3 rounded-xl border border-brand-200 bg-brand-50/60 px-4 py-3 text-sm text-brand-800 dark:border-brand-900/50 dark:bg-brand-500/10 dark:text-brand-200"
            >
              <svg class="size-5 shrink-0 animate-spin text-brand-600 dark:text-brand-400" viewBox="0 0 24 24" fill="none" aria-hidden="true">
                <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4" />
                <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8v4a4 4 0 00-4 4H4z" />
              </svg>
              <span>{@equity_loading}</span>
            </div>
          <% end %>

          <%= if @equity_error do %>
            <div class="mt-4 rounded-xl border border-amber-200 bg-amber-50 px-4 py-3 text-sm text-amber-900 dark:border-amber-900/60 dark:bg-amber-950/40 dark:text-amber-200">
              {@equity_error}
            </div>
          <% end %>

          <%= if @equity_insights != [] do %>
            <div class="mt-6 grid gap-4 md:grid-cols-2">
              <%= for ins <- @equity_insights do %>
                <div class="rounded-2xl border border-slate-200 p-5 dark:border-slate-800">
                  <div class="flex items-center justify-between gap-2">
                    <div class="flex items-center gap-2">
                      <span class="text-lg font-bold text-slate-900 dark:text-white">{ins.ticker}</span>
                      <span class={["rounded-full px-2.5 py-0.5 text-xs font-bold", signal_badge(ins.signal)]}>
                        {ins.emoji} {ins.signal} ({ins.score})
                      </span>
                    </div>
                    <span class="text-base font-semibold text-slate-900 dark:text-white">
                      ${fmt_opt(ins.indicators.close, 2)}
                    </span>
                  </div>

                  <div class="mt-3 grid grid-cols-3 gap-2 text-xs text-slate-500 dark:text-slate-400">
                    <div>RSI: <strong class="text-slate-800 dark:text-slate-200">{fmt_opt(ins.indicators.rsi, 1)}</strong></div>
                    <div>MACD: <strong class="text-slate-800 dark:text-slate-200">{fmt_opt(ins.indicators.macdHistogram, 3)}</strong></div>
                    <div>BB %B: <strong class="text-slate-800 dark:text-slate-200">{fmt_opt(ins.indicators.bbPctB, 2)}</strong></div>
                  </div>

                  <ul class="mt-3 space-y-1 text-xs text-slate-600 dark:text-slate-300">
                    <%= for reason <- ins.reasons do %>
                      <li>• {reason}</li>
                    <% end %>
                  </ul>

                  <%= if ins.aiSummary do %>
                    <div class="mt-3 rounded-xl bg-slate-50 p-3 text-xs leading-relaxed text-slate-700 dark:bg-slate-950 dark:text-slate-300">
                      {ins.aiSummary}
                    </div>
                  <% end %>
                  <%= if ins.aiNote do %>
                    <p class="mt-2 text-xs text-slate-400">{ins.aiNote}</p>
                  <% end %>
                </div>
              <% end %>
            </div>
          <% end %>
        </div>
      <% end %>
    </div>
    """
  end
end
