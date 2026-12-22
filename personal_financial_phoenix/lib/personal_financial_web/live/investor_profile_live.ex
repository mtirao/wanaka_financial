defmodule PersonalFinancialWeb.InvestorProfileLive do
  @moduledoc """
  Investing hub (`/investor-profile`):
  - Investor Profile matching the React, Apple, and Android experience:
    yearly review status banner, 5-band risk tier meter, Financial Capacity vs
    Risk Tolerance scoring breakdown with dynamic explanation note, ranked
    target allocation bars, 8-item answers summary grid, empty-state discovery
    card, and two-step Assessment modal with tappable choice cards.
  - Equity Technical Insights & per-user AI narratives (`?tab=equities`) with
    async loading spinner states.
  """
  use PersonalFinancialWeb, :live_view

  alias PersonalFinancial.{Events, Holdings, InvestorProfiles}
  alias PersonalFinancial.Equities.Service, as: EquityService
  alias PersonalFinancialWeb.LiveAuth

  @risk_tiers [
    %{
      id: "conservative",
      label: "Conservative",
      from: 0,
      description: "Protecting what you have matters most. Expect steady, modest growth with small swings."
    },
    %{
      id: "moderate",
      label: "Moderate",
      from: 20,
      description: "Mostly stability, with some growth. Short-term drops should stay limited."
    },
    %{
      id: "balanced",
      label: "Balanced",
      from: 40,
      description: "An even trade-off between growth and stability; ups and downs along the way."
    },
    %{
      id: "growth",
      label: "Growth",
      from: 60,
      description: "Long-term growth comes first, accepting noticeable drops along the way."
    },
    %{
      id: "aggressive",
      label: "Aggressive",
      from: 80,
      description: "Maximum long-term growth, riding out large and frequent swings."
    }
  ]

  @experience_options [
    %{value: "beginner", label: "Beginner", description: "New to investing"},
    %{value: "intermediate", label: "Intermediate", description: "Some funds or shares"},
    %{value: "advanced", label: "Advanced", description: "Years of active investing"}
  ]

  @reaction_options [
    %{value: "sell_everything", label: "Sell everything", description: "Get out before it gets worse"},
    %{value: "sell_some", label: "Sell some", description: "Reduce the risk a little"},
    %{value: "hold", label: "Hold and wait", description: "Stay put until it recovers"},
    %{value: "buy_more", label: "Buy more", description: "Prices are on sale"}
  ]

  @allocation_classes [
    %{key: :equitiesPct, label: "Equities", description: "Shares and stock funds", bar_class: "bg-brand-600 dark:bg-brand-500"},
    %{key: :fixedIncomePct, label: "Fixed income", description: "Bonds and bond funds", bar_class: "bg-sky-500 dark:bg-sky-400"},
    %{key: :alternativesPct, label: "Alternatives", description: "Real estate, commodities, crypto", bar_class: "bg-violet-500 dark:bg-violet-400"},
    %{key: :cashPct, label: "Cash", description: "Savings and money market", bar_class: "bg-amber-500 dark:bg-amber-400"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    uid = socket.assigns.current_user.user_id
    if connected?(socket), do: Events.subscribe(uid)

    {:ok,
     socket
     |> assign(:page_title, "Investor profile · Wanaka")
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
     |> assign(:risk_tiers, @risk_tiers)
     |> assign(:experience_options, @experience_options)
     |> assign(:reaction_options, @reaction_options)
     |> load_profile()}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    tab = if params["tab"] == "equities", do: "equities", else: "profile"
    assessing = params["assess"] in ["1", "true"]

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
    {:noreply,
     socket
     |> assign(assessing: false, form_error: nil)
     |> push_patch(to: "/investor-profile", replace: true)}
  end

  def handle_event("submit_assessment", params, socket) do
    uid = socket.assigns.current_user.user_id

    with {:ok, horizon} <- parse_int(params["time_horizon_years"], "Investment horizon"),
         {:ok, ef_months} <- parse_int(params["emergency_fund_months"], "Emergency fund"),
         {:ok, investable} <- parse_float(params["investable_amount"], "Amount to invest"),
         {:ok, monthly} <- parse_float(params["monthly_contribution"], "Added every month"),
         {:ok, max_loss} <- parse_int(params["max_acceptable_loss_pct"], "Largest acceptable loss") do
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
           |> load_profile()
           |> push_patch(to: "/investor-profile", replace: true)}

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

  # ------------------------------------------------------------------ Helpers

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

  defp tier_meta(tier_id) do
    Enum.find(@risk_tiers, hd(@risk_tiers), &(&1.id == tier_id))
  end

  defp experience_label(val) do
    case Enum.find(@experience_options, &(&1.value == val)) do
      %{label: lbl} -> lbl
      _ -> String.capitalize(to_string(val))
    end
  end

  defp reaction_label(val) do
    case Enum.find(@reaction_options, &(&1.value == val)) do
      %{label: lbl} -> lbl
      _ -> val |> to_string() |> String.replace("_", " ") |> String.capitalize()
    end
  end

  defp scoring_note(%{capacityScore: cap, toleranceScore: tol}) do
    cond do
      cap < tol ->
        "Your score is the lower of the two: your financial capacity sets the limit. A longer investment horizon or a bigger emergency fund would raise it."

      tol < cap ->
        "Your score is the lower of the two: your comfort with risk sets it, even though your finances could handle more."

      true ->
        "Your score is the lower of the two; here they match."
    end
  end

  defp ranked_allocations(target) do
    @allocation_classes
    |> Enum.map(fn cls -> Map.put(cls, :pct, Map.get(target, cls.key, 0)) end)
    |> Enum.sort_by(& &1.pct, :desc)
  end

  defp plural(1, unit), do: "1 #{unit}"
  defp plural(n, unit), do: "#{n} #{unit}s"

  defp signal_badge("BUY"), do: "bg-emerald-50 text-emerald-700 dark:bg-emerald-950/60 dark:text-emerald-300"
  defp signal_badge("SELL"), do: "bg-rose-50 text-rose-700 dark:bg-rose-950/60 dark:text-rose-300"
  defp signal_badge(_), do: "bg-amber-50 text-amber-700 dark:bg-amber-950/60 dark:text-amber-300"

  defp fmt_opt(nil, _), do: "—"
  defp fmt_opt(v, dec) when is_number(v), do: :erlang.float_to_binary(v * 1.0, decimals: dec)

  defp num_str(nil), do: ""
  defp num_str(v), do: :erlang.float_to_binary(to_float(v), decimals: 2)

  defp meter_width(value) when is_number(value) and value > 0, do: max(value, 2)
  defp meter_width(_), do: 0

  # ------------------------------------------------------------------ Render

  @impl true
  def render(assigns) do
    ~H"""
    <div class="space-y-6">
      <!-- Page Header -->
      <div class="flex flex-wrap items-end justify-between gap-4">
        <div>
          <h1 class="text-2xl font-bold tracking-tight text-slate-900 sm:text-3xl dark:text-white">
            {if @tab == "profile", do: "Investor profile", else: "Equity insights"}
          </h1>
          <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">
            {if @tab == "profile",
              do: "How much investment risk suits you, and how to split your money.",
              else: "Technical indicators, composite BUY/HOLD/SELL signals, and AI narratives."}
          </p>
        </div>

        <div class="flex flex-wrap items-center gap-3">
          <%= if @tab == "profile" && @investor_profile do %>
            <button
              type="button"
              phx-click="start_assessment"
              class="inline-flex items-center gap-2 rounded-xl border border-slate-200 bg-white px-4 py-2 text-sm font-semibold text-slate-700 shadow-xs transition-colors hover:bg-slate-50 dark:border-slate-800 dark:bg-slate-900 dark:text-slate-200 dark:hover:bg-slate-800"
            >
              <.rotate_icon class="size-4" />
              <span>Retake assessment</span>
            </button>
          <% end %>

          <div class="inline-flex rounded-xl border border-slate-200 bg-white p-1 shadow-xs dark:border-slate-800 dark:bg-slate-900">
            <button
              type="button"
              phx-click="select_tab"
              phx-value-tab="profile"
              class={[
                "rounded-lg px-3.5 py-1.5 text-sm font-medium transition-colors",
                @tab == "profile" && "bg-brand-50 text-brand-700 dark:bg-brand-500/15 dark:text-brand-400",
                @tab != "profile" && "text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-white"
              ]}
            >
              Investor Profile
            </button>
            <button
              type="button"
              phx-click="select_tab"
              phx-value-tab="equities"
              class={[
                "rounded-lg px-3.5 py-1.5 text-sm font-medium transition-colors",
                @tab == "equities" && "bg-brand-50 text-brand-700 dark:bg-brand-500/15 dark:text-brand-400",
                @tab != "equities" && "text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-white"
              ]}
            >
              Equity Insights
            </button>
          </div>
        </div>
      </div>

      <!-- INVESTOR PROFILE TAB -->
      <%= if @tab == "profile" do %>
        <%= if @investor_profile do %>
          <% p = @investor_profile %>
          <% tier = tier_meta(p.riskTier) %>
          <% due_label = format_date(p.reviewDueAt) %>

          <!-- Review Status Bar -->
          <%= case @investor_standing do %>
            <% %{status: :expired} -> %>
              <div
                role="alert"
                class="flex flex-wrap items-center gap-3 rounded-2xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-900 sm:flex-nowrap dark:border-amber-900/60 dark:bg-amber-950/40 dark:text-amber-200"
              >
                <.shield_alert_icon class="size-5 shrink-0 text-amber-600 dark:text-amber-400" />
                <p class="min-w-0 flex-1">
                  <span class="font-semibold">Your yearly review was due on {due_label}.</span>
                  Until you retake the assessment you can still see and delete your information, but not add or change it.
                </p>
                <button
                  type="button"
                  phx-click="start_assessment"
                  class="shrink-0 rounded-xl bg-amber-600 px-4 py-2 text-xs font-semibold text-white hover:bg-amber-700"
                >
                  Review now
                </button>
              </div>
            <% %{status: :due_soon} -> %>
              <p class="flex items-center gap-2 text-sm text-slate-600 dark:text-slate-300">
                <.calendar_clock_icon class="size-4 shrink-0 text-amber-600 dark:text-amber-400" />
                <span>
                  Your yearly review is due on {due_label} (within 30 days). Retake the assessment before then to keep adding information.
                </span>
              </p>
            <% _ -> %>
              <p class="flex items-center gap-2 text-sm text-slate-600 dark:text-slate-300">
                <.shield_check_icon class="size-4 shrink-0 text-brand-600 dark:text-brand-500" />
                <span>
                  Up to date. Your investor profile is reviewed once a year; next review by {due_label}.
                </span>
              </p>
          <% end %>

          <!-- Main 2-Column Risk Profile + Ranked Target Allocation -->
          <div class="grid gap-6 lg:grid-cols-[3fr_2fr]">
            <!-- Risk Profile & Scoring Breakdown Card -->
            <div class="rounded-2xl border border-slate-200 bg-white p-5 shadow-xs sm:p-6 dark:border-slate-800 dark:bg-slate-900">
              <p class="text-sm font-medium text-slate-500 dark:text-slate-400">Your risk profile</p>
              <div class="mt-1 flex flex-wrap items-baseline gap-x-3 gap-y-1">
                <h2 class="text-4xl font-semibold tracking-tight text-slate-900 dark:text-white">{tier.label}</h2>
                <p class="text-sm tabular-nums text-slate-500 dark:text-slate-400">
                  Score <span class="font-semibold text-slate-900 dark:text-white">{p.riskScore}</span> / 100
                </p>
              </div>
              <p class="mt-2 max-w-prose text-sm leading-relaxed text-slate-600 dark:text-slate-300">
                {tier.description}
              </p>

              <!-- 5-Band Tier Meter -->
              <div class="mt-6">
                <div
                  role="meter"
                  aria-label="Risk score"
                  aria-valuemin="0"
                  aria-valuemax="100"
                  aria-valuenow={p.riskScore}
                  aria-valuetext={"#{p.riskScore} of 100, #{tier.label}"}
                  class="relative h-3 overflow-hidden rounded-full bg-brand-100 dark:bg-brand-500/15"
                >
                  <div
                    class="h-full rounded-full bg-brand-600 transition-all duration-300 dark:bg-brand-500"
                    style={"width: #{meter_width(p.riskScore)}%"}
                  />
                  <%= for boundary <- [20, 40, 60, 80] do %>
                    <span
                      aria-hidden="true"
                      class="absolute inset-y-0 w-0.5 -translate-x-1/2 bg-white dark:bg-slate-900"
                      style={"left: #{boundary}%"}
                    />
                  <% end %>
                </div>

                <ol class="mt-2 grid grid-cols-5 text-center text-xs" aria-hidden="true">
                  <%= for t <- @risk_tiers do %>
                    <li class={[
                      "truncate px-0.5",
                      t.id == p.riskTier && "font-semibold text-slate-900 dark:text-white",
                      t.id != p.riskTier && "text-slate-400 max-sm:invisible dark:text-slate-500"
                    ]}>
                      {t.label}
                    </li>
                  <% end %>
                </ol>
              </div>

              <!-- How It Was Scored -->
              <div class="mt-8 space-y-4 border-t border-slate-100 pt-6 dark:border-slate-800">
                <h3 class="text-sm font-semibold text-slate-900 dark:text-white">How it was scored</h3>

                <.score_row label="Financial capacity" hint="What you can afford" value={p.capacityScore} />
                <.score_row label="Risk tolerance" hint="What you’re comfortable with" value={p.toleranceScore} />

                <p class="pt-1 text-sm leading-relaxed text-slate-500 dark:text-slate-400">
                  {scoring_note(p)}
                </p>
              </div>
            </div>

            <!-- Ranked Target Allocation Card -->
            <div class="rounded-2xl border border-slate-200 bg-white p-5 shadow-xs sm:p-6 dark:border-slate-800 dark:bg-slate-900">
              <h2 class="text-base font-semibold text-slate-900 dark:text-white">Target allocation</h2>
              <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">
                A suggested split for a {String.downcase(tier.label)} investor.
              </p>

              <!-- Compact proportional split preview bar -->
              <div class="mt-5 flex h-2.5 w-full overflow-hidden rounded-full bg-slate-100 dark:bg-slate-800">
                <%= for row <- ranked_allocations(p.targetAllocation) do %>
                  <%= if row.pct > 0 do %>
                    <div class={row.bar_class} style={"width: #{row.pct}%"} title={"#{row.label}: #{row.pct}%"} />
                  <% end %>
                <% end %>
              </div>

              <ul class="mt-6 space-y-5">
                <%= for row <- ranked_allocations(p.targetAllocation) do %>
                  <li>
                    <div class="flex items-baseline justify-between gap-3 text-sm">
                      <span class="min-w-0">
                        <span class="font-medium text-slate-900 dark:text-white">{row.label}</span>
                        <span class="ml-2 hidden text-slate-400 sm:inline dark:text-slate-500">{row.description}</span>
                      </span>
                      <span class="shrink-0 font-semibold tabular-nums text-slate-900 dark:text-white">{row.pct}%</span>
                    </div>
                    <p class="mt-0.5 text-xs text-slate-400 sm:hidden dark:text-slate-500">{row.description}</p>
                    <div class="mt-2 h-2 overflow-hidden rounded-full bg-slate-100 dark:bg-slate-800">
                      <div class={["h-2 rounded-full", row.bar_class]} style={"width: #{row.pct}%"} />
                    </div>
                  </li>
                <% end %>
              </ul>
            </div>
          </div>

          <!-- Your Answers (8-Item Summary Grid) -->
          <div class="rounded-2xl border border-slate-200 bg-white p-5 shadow-xs sm:p-6 dark:border-slate-800 dark:bg-slate-900">
            <h2 class="text-base font-semibold text-slate-900 dark:text-white">Your answers</h2>
            <dl class="mt-4 grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
              <.answer_item icon={:calendar} label="Investment horizon" value={plural(p.capacity.timeHorizonYears, "year")} />
              <.answer_item icon={:lifebuoy} label="Emergency fund" value={plural(p.capacity.emergencyFundMonths, "month")} />
              <.answer_item icon={:coins} label="Amount to invest" value={format_money(p.capacity.investableAmount, p.capacity.currency)} />
              <.answer_item icon={:piggy_bank} label="Added every month" value={format_money(p.capacity.monthlyContribution, p.capacity.currency)} />
              <.answer_item icon={:graduation} label="Experience" value={experience_label(p.tolerance.experienceLevel)} />
              <.answer_item icon={:waves} label="After a 20% drop" value={reaction_label(p.tolerance.marketDropReaction)} />
              <.answer_item icon={:trending_down} label="Largest acceptable loss" value={"#{p.tolerance.maxAcceptableLossPct}% a year"} />
              <.answer_item icon={:leaf} label="Sustainable (ESG)" value={if p.tolerance.esgPreference, do: "Preferred", else: "No preference"} />
            </dl>
          </div>

          <!-- Informational Disclaimer -->
          <p class="flex items-start gap-1.5 text-xs text-slate-500 dark:text-slate-400">
            <.info_icon class="mt-px size-3.5 shrink-0" />
            <span>
              Last assessed {format_date(p.updatedAt)}. This is general guidance based on your answers, not personal financial advice.
            </span>
          </p>
        <% else %>
          <!-- Empty State (no investor profile yet) -->
          <div class="space-y-6">
            <div class="rounded-2xl border border-slate-200 bg-white px-6 py-14 text-center shadow-xs dark:border-slate-800 dark:bg-slate-900">
              <div class="mx-auto flex size-14 items-center justify-center rounded-2xl bg-brand-50 text-brand-600 dark:bg-brand-500/15 dark:text-brand-400">
                <.chart_pie_icon class="size-7" />
              </div>
              <h2 class="mt-5 text-xl font-semibold tracking-tight text-slate-900 dark:text-white">
                Discover your investor profile
              </h2>
              <p class="mx-auto mt-2 max-w-lg text-sm leading-relaxed text-slate-600 dark:text-slate-400">
                Answer eight quick questions about your finances and your comfort with risk to get a risk profile and a suggested asset allocation. It’s required before you add assets, debts or expenses, and you’ll review it once a year.
              </p>
              <div class="mt-6">
                <button
                  type="button"
                  phx-click="start_assessment"
                  class="inline-flex items-center gap-2 rounded-xl bg-gradient-to-r from-brand-600 to-sky-600 px-5 py-2.5 text-sm font-semibold text-white shadow-sm transition-all hover:from-brand-700 hover:to-sky-700"
                >
                  Take the assessment
                </button>
              </div>
            </div>

            <p class="flex items-start gap-1.5 text-xs text-slate-500 dark:text-slate-400">
              <.info_icon class="mt-px size-3.5 shrink-0" />
              <span>
                Investor profile results and suggested allocations are general informational guidance, not personal financial, investment, or tax advice.
              </span>
            </p>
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
                    <span class="text-base font-semibold tabular-nums text-slate-900 dark:text-white">
                      ${fmt_opt(ins.indicators.close, 2)}
                    </span>
                  </div>

                  <div class="mt-3 grid grid-cols-3 gap-2 text-xs text-slate-500 dark:text-slate-400">
                    <div>RSI: <strong class="tabular-nums text-slate-800 dark:text-slate-200">{fmt_opt(ins.indicators.rsi, 1)}</strong></div>
                    <div>MACD: <strong class="tabular-nums text-slate-800 dark:text-slate-200">{fmt_opt(ins.indicators.macdHistogram, 3)}</strong></div>
                    <div>BB %B: <strong class="tabular-nums text-slate-800 dark:text-slate-200">{fmt_opt(ins.indicators.bbPctB, 2)}</strong></div>
                  </div>

                  <ul class="mt-3 space-y-1 text-xs text-slate-600 dark:text-slate-300">
                    <%= for reason <- ins.reasons do %>
                      <li>• {reason}</li>
                    <% end %>
                  </ul>

                  <%= if ins.aiSummary do %>
                    <div class="mt-3 rounded-xl border border-brand-200/70 bg-brand-50/40 p-3 text-xs leading-relaxed text-slate-700 dark:border-brand-900/50 dark:bg-brand-500/10 dark:text-slate-200">
                      <p class="mb-1 text-[11px] font-semibold uppercase tracking-wide text-brand-700 dark:text-brand-300">
                        ✨ AI Summary · {@ai_engine.label} ({@ai_engine.model})
                      </p>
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

      <!-- ASSESSMENT MODAL DIALOG -->
      <%= if @assessing do %>
        <% cur_exp = if @investor_profile, do: @investor_profile.tolerance.experienceLevel, else: "intermediate" %>
        <% cur_react = if @investor_profile, do: @investor_profile.tolerance.marketDropReaction, else: "hold" %>
        <div
          class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/60 p-4 backdrop-blur-xs"
          role="dialog"
          aria-modal="true"
          aria-labelledby="assessment-dialog-title"
        >
          <div class="max-h-[90vh] w-full max-w-2xl overflow-y-auto rounded-2xl border border-slate-200 bg-white p-6 shadow-2xl dark:border-slate-800 dark:bg-slate-900">
            <div class="flex items-start justify-between gap-4">
              <div>
                <h2 id="assessment-dialog-title" class="text-lg font-semibold text-slate-900 dark:text-white">
                  {if @investor_profile, do: "Retake Investor Risk Assessment", else: "Investor Risk Assessment"}
                </h2>
                <p class="mt-0.5 text-sm text-slate-500 dark:text-slate-400">
                  Eight quick questions about your finances and how you feel about risk.
                </p>
              </div>
              <button
                type="button"
                phx-click="cancel_assessment"
                class="rounded-lg px-2 py-1 text-sm text-slate-400 hover:bg-slate-100 hover:text-slate-700 dark:hover:bg-slate-800 dark:hover:text-slate-200"
                aria-label="Close"
              >
                ✕
              </button>
            </div>

            <%= if @form_error do %>
              <div class="mt-4 rounded-xl border border-rose-200 bg-rose-50 px-4 py-3 text-sm text-rose-800 dark:border-rose-900/60 dark:bg-rose-950/40 dark:text-rose-200">
                {@form_error}
              </div>
            <% end %>

            <form phx-submit="submit_assessment" class="mt-6 space-y-6">
              <!-- Step 1: Your finances -->
              <section class="space-y-4">
                <h3 class="flex items-center gap-2 text-sm font-semibold text-slate-900 dark:text-white">
                  <span class="flex size-6 items-center justify-center rounded-full bg-brand-50 text-xs font-bold text-brand-700 dark:bg-brand-500/15 dark:text-brand-400">
                    1
                  </span>
                  Your finances
                </h3>

                <div class="grid gap-4 sm:grid-cols-2">
                  <div>
                    <label for="horizon" class="block text-sm font-medium text-slate-700 dark:text-slate-300">
                      Investment horizon (years)
                    </label>
                    <input
                      id="horizon"
                      name="time_horizon_years"
                      type="number"
                      min="1"
                      max="60"
                      required
                      placeholder="e.g. 15"
                      value={if @investor_profile, do: @investor_profile.capacity.timeHorizonYears, else: 10}
                      class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                    />
                  </div>
                  <div>
                    <label for="ef_months" class="block text-sm font-medium text-slate-700 dark:text-slate-300">
                      Emergency fund (months)
                    </label>
                    <input
                      id="ef_months"
                      name="emergency_fund_months"
                      type="number"
                      min="0"
                      max="120"
                      required
                      placeholder="Months of expenses saved"
                      value={if @investor_profile, do: @investor_profile.capacity.emergencyFundMonths, else: 6}
                      class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                    />
                  </div>
                </div>

                <div class="grid gap-4 sm:grid-cols-[1fr_1fr_7rem]">
                  <div>
                    <label for="investable" class="block text-sm font-medium text-slate-700 dark:text-slate-300">
                      Amount to invest
                    </label>
                    <input
                      id="investable"
                      name="investable_amount"
                      type="number"
                      step="0.01"
                      min="1"
                      required
                      value={if @investor_profile, do: num_str(@investor_profile.capacity.investableAmount), else: "10000"}
                      class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                    />
                  </div>
                  <div>
                    <label for="monthly_contrib" class="block text-sm font-medium text-slate-700 dark:text-slate-300">
                      Added every month
                    </label>
                    <input
                      id="monthly_contrib"
                      name="monthly_contribution"
                      type="number"
                      step="0.01"
                      min="0"
                      required
                      value={if @investor_profile, do: num_str(@investor_profile.capacity.monthlyContribution), else: "500"}
                      class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                    />
                  </div>
                  <div>
                    <label for="inv_currency" class="block text-sm font-medium text-slate-700 dark:text-slate-300">
                      Currency
                    </label>
                    <select
                      id="inv_currency"
                      name="currency"
                      class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                    >
                      <%= for curr <- supported_currencies() do %>
                        <option value={curr} selected={curr == (if @investor_profile, do: @investor_profile.capacity.currency, else: @base_currency)}>
                          {curr}
                        </option>
                      <% end %>
                    </select>
                  </div>
                </div>
              </section>

              <!-- Step 2: Your attitude to risk -->
              <section class="space-y-4 border-t border-slate-100 pt-5 dark:border-slate-800">
                <h3 class="flex items-center gap-2 text-sm font-semibold text-slate-900 dark:text-white">
                  <span class="flex size-6 items-center justify-center rounded-full bg-brand-50 text-xs font-bold text-brand-700 dark:bg-brand-500/15 dark:text-brand-400">
                    2
                  </span>
                  Your attitude to risk
                </h3>

                <!-- Investing experience radio cards -->
                <fieldset class="space-y-2">
                  <legend class="text-sm font-medium text-slate-700 dark:text-slate-300">Investing experience</legend>
                  <div class="grid gap-2 sm:grid-cols-3">
                    <%= for opt <- @experience_options do %>
                      <label class="relative cursor-pointer">
                        <input
                          type="radio"
                          name="experience_level"
                          value={opt.value}
                          checked={opt.value == cur_exp}
                          class="peer sr-only"
                        />
                        <span class="flex h-full flex-col gap-0.5 rounded-xl border border-slate-200 px-3 py-2.5 text-sm transition-colors hover:border-slate-300 peer-checked:border-brand-500 peer-checked:bg-brand-50 dark:border-slate-800 dark:hover:border-slate-700 dark:peer-checked:border-brand-500 dark:peer-checked:bg-emerald-950/40">
                          <span class="font-medium text-slate-900 dark:text-white">{opt.label}</span>
                          <span class="text-xs text-slate-500 dark:text-slate-400">{opt.description}</span>
                        </span>
                      </label>
                    <% end %>
                  </div>
                </fieldset>

                <!-- Market drop reaction radio cards -->
                <fieldset class="space-y-2">
                  <legend class="text-sm font-medium text-slate-700 dark:text-slate-300">
                    If your investments dropped 20% in a month, you would…
                  </legend>
                  <div class="grid grid-cols-2 gap-2">
                    <%= for opt <- @reaction_options do %>
                      <label class="relative cursor-pointer">
                        <input
                          type="radio"
                          name="market_drop_reaction"
                          value={opt.value}
                          checked={opt.value == cur_react}
                          class="peer sr-only"
                        />
                        <span class="flex h-full flex-col gap-0.5 rounded-xl border border-slate-200 px-3 py-2.5 text-sm transition-colors hover:border-slate-300 peer-checked:border-brand-500 peer-checked:bg-brand-50 dark:border-slate-800 dark:hover:border-slate-700 dark:peer-checked:border-brand-500 dark:peer-checked:bg-emerald-950/40">
                          <span class="font-medium text-slate-900 dark:text-white">{opt.label}</span>
                          <span class="text-xs text-slate-500 dark:text-slate-400">{opt.description}</span>
                        </span>
                      </label>
                    <% end %>
                  </div>
                </fieldset>

                <div>
                  <label for="max_loss" class="block text-sm font-medium text-slate-700 dark:text-slate-300">
                    Largest yearly loss you could accept (%)
                  </label>
                  <input
                    id="max_loss"
                    name="max_acceptable_loss_pct"
                    type="number"
                    min="0"
                    max="100"
                    required
                    placeholder="e.g. 20"
                    value={if @investor_profile, do: @investor_profile.tolerance.maxAcceptableLossPct, else: 20}
                    class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                  />
                </div>

                <label class="flex cursor-pointer items-start gap-3 rounded-xl border border-slate-200 p-3.5 text-sm transition-colors hover:border-slate-300 dark:border-slate-800 dark:hover:border-slate-700">
                  <input
                    type="checkbox"
                    name="esg_preference"
                    value="true"
                    checked={if @investor_profile, do: @investor_profile.tolerance.esgPreference, else: false}
                    class="mt-0.5 size-4 rounded border-slate-300 text-brand-600"
                  />
                  <span>
                    <span class="flex items-center gap-1.5 font-medium text-slate-900 dark:text-white">
                      <.answer_svg name={:leaf} class="size-4 text-brand-600 dark:text-brand-400" />
                      Prefer sustainable (ESG) investments
                    </span>
                    <span class="block text-xs text-slate-500 dark:text-slate-400">
                      Environmental, social and governance criteria.
                    </span>
                  </span>
                </label>
              </section>

              <p class="flex items-start gap-1.5 text-xs text-slate-500 dark:text-slate-400">
                <.info_icon class="mt-px size-3.5 shrink-0" />
                <span>
                  This assessment generates general informational guidance based on your answers and does not constitute personal financial, investment, or tax advice.
                </span>
              </p>

              <div class="flex justify-end gap-2 border-t border-slate-100 pt-4 dark:border-slate-800">
                <button
                  type="button"
                  phx-click="cancel_assessment"
                  class="rounded-xl border border-slate-300 px-4 py-2 text-sm font-medium text-slate-700 hover:bg-slate-50 dark:border-slate-700 dark:text-slate-200 dark:hover:bg-slate-800"
                >
                  Cancel
                </button>
                <button
                  type="submit"
                  class="rounded-xl bg-brand-600 px-5 py-2 text-sm font-semibold text-white hover:bg-brand-700"
                >
                  {if @investor_profile, do: "Update my profile", else: "See my profile"}
                </button>
              </div>
            </form>
          </div>
        </div>
      <% end %>
    </div>
    """
  end

  # ------------------------------------------------------------------ Subcomponents

  attr :label, :string, required: true
  attr :hint, :string, required: true
  attr :value, :integer, required: true

  defp score_row(assigns) do
    ~H"""
    <div>
      <div class="flex items-baseline justify-between gap-3 text-sm">
        <span>
          <span class="font-medium text-slate-900 dark:text-white">{@label}</span>
          <span class="ml-2 hidden text-slate-400 sm:inline dark:text-slate-500">{@hint}</span>
        </span>
        <span class="font-semibold tabular-nums text-slate-900 dark:text-white">{@value}</span>
      </div>
      <div
        role="meter"
        aria-label={@label}
        aria-valuemin="0"
        aria-valuemax="100"
        aria-valuenow={@value}
        class="mt-2 h-2 overflow-hidden rounded-full bg-brand-100 dark:bg-brand-500/15"
      >
        <div
          class="h-2 rounded-full bg-brand-600 dark:bg-brand-500"
          style={"width: #{meter_width(@value)}%"}
        />
      </div>
    </div>
    """
  end

  attr :icon, :atom, required: true
  attr :label, :string, required: true
  attr :value, :string, required: true

  defp answer_item(assigns) do
    ~H"""
    <div class="flex items-start gap-3">
      <div class="flex size-9 shrink-0 items-center justify-center rounded-xl bg-slate-100 text-slate-500 dark:bg-slate-800 dark:text-slate-400">
        <.answer_svg name={@icon} class="size-4" />
      </div>
      <div class="min-w-0">
        <dt class="text-xs font-medium text-slate-500 dark:text-slate-400">{@label}</dt>
        <dd class="truncate text-sm font-medium text-slate-900 dark:text-white">{@value}</dd>
      </div>
    </div>
    """
  end

  # ------------------------------------------------------------------ Inline SVG Icons

  attr :name, :atom, required: true
  attr :class, :string, default: "size-4"

  defp answer_svg(%{name: :calendar} = assigns), do: calendar_clock_icon(assigns)

  defp answer_svg(%{name: :lifebuoy} = assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <circle cx="12" cy="12" r="10" />
      <circle cx="12" cy="12" r="4" />
      <path d="m4.93 4.93 4.24 4.24" />
      <path d="m14.83 9.17 4.24-4.24" />
      <path d="m14.83 14.83 4.24 4.24" />
      <path d="m9.17 14.83-4.24 4.24" />
    </svg>
    """
  end

  defp answer_svg(%{name: :coins} = assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <circle cx="8" cy="8" r="6" />
      <path d="M18.09 10.37A6 6 0 1 1 10.34 18" />
      <path d="M7 6h1v4" />
      <path d="m16.71 13.88.7.71-2.82 2.82" />
    </svg>
    """
  end

  defp answer_svg(%{name: :piggy_bank} = assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <path d="M19 5c-1.5 0-2.8 1.4-3 2-3.5-1.5-11-.3-11 5 0 1.8 0 3 2 4.5V20h4v-2h3v2h4v-4c1-.5 1.7-1 2-2h2v-4h-2c0-1-.5-1.5-1-2V5z" />
      <path d="M2 9v1c0 1.1.9 2 2 2h1" />
      <path d="M16 11h.01" />
    </svg>
    """
  end

  defp answer_svg(%{name: :graduation} = assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <path d="M21.42 10.922a1 1 0 0 0-.019-1.838L12.83 5.18a2 2 0 0 0-1.66 0L2.6 9.08a1 1 0 0 0 0 1.832l8.57 3.908a2 2 0 0 0 1.66 0z" />
      <path d="M22 10v6" />
      <path d="M6 12.5V16a6 3 0 0 0 12 0v-3.5" />
    </svg>
    """
  end

  defp answer_svg(%{name: :waves} = assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <path d="M2 6c.6.5 1.2 1 2.5 1C7 7 7 5 9.5 5c2.6 0 2.4 2 5 2 2.5 0 2.5-2 5-2 1.3 0 1.9.5 2.5 1" />
      <path d="M2 12c.6.5 1.2 1 2.5 1 2.5 0 2.5-2 5-2 2.6 0 2.4 2 5 2 2.5 0 2.5-2 5-2 1.3 0 1.9.5 2.5 1" />
      <path d="M2 18c.6.5 1.2 1 2.5 1 2.5 0 2.5-2 5-2 2.6 0 2.4 2 5 2 2.5 0 2.5-2 5-2 1.3 0 1.9.5 2.5 1" />
    </svg>
    """
  end

  defp answer_svg(%{name: :trending_down} = assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <polyline points="22 17 13.5 8.5 8.5 13.5 2 7" />
      <polyline points="16 17 22 17 22 11" />
    </svg>
    """
  end

  defp answer_svg(%{name: :leaf} = assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <path d="M11 20A7 7 0 0 1 9.8 6.1C15.5 5 17 4.48 19 2c1 2 2 4.18 2 8 0 5.5-4.78 10-10 10Z" />
      <path d="M2 21c0-3 1.85-5.36 5.08-6C9.5 14.52 12 13 13 12" />
    </svg>
    """
  end

  attr :class, :string, default: "size-4"

  defp calendar_clock_icon(assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <path d="M21 7.5V6a2 2 0 0 0-2-2H5a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h3.5" />
      <path d="M16 2v4" />
      <path d="M8 2v4" />
      <path d="M3 10h5" />
      <circle cx="16" cy="16" r="6" />
      <path d="M16 14v2l1 1" />
    </svg>
    """
  end

  attr :class, :string, default: "size-4"

  defp shield_check_icon(assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <path d="M20 13c0 5-3.5 7.5-7.66 8.95a1 1 0 0 1-.67-.01C7.5 20.5 4 18 4 13V6a1 1 0 0 1 1-1c2 0 4.5-1.2 6.24-2.72a1.17 1.17 0 0 1 1.52 0C14.51 3.81 17 5 19 5a1 1 0 0 1 1 1z" />
      <path d="m9 12 2 2 4-4" />
    </svg>
    """
  end

  attr :class, :string, default: "size-5"

  defp shield_alert_icon(assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <path d="M20 13c0 5-3.5 7.5-7.66 8.95a1 1 0 0 1-.67-.01C7.5 20.5 4 18 4 13V6a1 1 0 0 1 1-1c2 0 4.5-1.2 6.24-2.72a1.17 1.17 0 0 1 1.52 0C14.51 3.81 17 5 19 5a1 1 0 0 1 1 1z" />
      <path d="M12 8v4" />
      <path d="M12 16h.01" />
    </svg>
    """
  end

  attr :class, :string, default: "size-4"

  defp rotate_icon(assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <path d="M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8" />
      <path d="M3 3v5h5" />
    </svg>
    """
  end

  attr :class, :string, default: "size-7"

  defp chart_pie_icon(assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <path d="M21 12c.552 0 1.005-.449.95-.998a10 10 0 0 0-8.953-8.951c-.55-.055-.998.398-.998.95v8a1 1 0 0 0 1 1z" />
      <path d="M21.21 15.89A10 10 0 1 1 8 2.83" />
    </svg>
    """
  end

  attr :class, :string, default: "size-3.5"

  defp info_icon(assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <circle cx="12" cy="12" r="10" />
      <path d="M12 16v-4" />
      <path d="M12 8h.01" />
    </svg>
    """
  end
end
