defmodule PersonalFinancialWeb.HomeLive do
  @moduledoc """
  Public marketing & product landing page (`/`), matching the full Wanaka
  landing experience with hero dashboard preview, core pillars, 6-feature grid,
  3-step walkthrough, privacy/security + multi-platform showcase, bottom CTA
  banner, and legal footer.
  """
  use PersonalFinancialWeb, :live_view

  @equities_url "https://equities.wanaka.com.ar"

  @nav_links [
    %{href: "#features", label: "Features"},
    %{href: "#equities", label: "Equity Intelligence"},
    %{href: "#how-it-works", label: "How it works"},
    %{href: "#security", label: "Security"},
    %{href: "#platforms", label: "Platforms"}
  ]

  @pillars [
    %{
      title: "One true net worth number",
      description:
        "Combine assets, liabilities, and expenses across currencies into a single, dated timeline you can trust."
    },
    %{
      title: "Spend smarter every week",
      description:
        "Compare store unit prices, monitor month-over-month pace, and catch impulse spending windows early."
    },
    %{
      title: "Invest with annual discipline",
      description:
        "Anchor every decision to your real financial capacity and risk tolerance with structured yearly check-ins."
    }
  ]

  @features [
    %{
      icon: :dashboard,
      accent: "bg-brand-500/10 text-brand-600 dark:text-brand-400",
      title: "Net Worth & Multi-Currency Overview",
      description:
        "See your complete balance sheet at a glance. Convert holdings and spending into your preferred base currency with 3M, 1Y, and All-time history charts."
    },
    %{
      icon: :wallet,
      accent: "bg-sky-500/10 text-sky-600 dark:text-sky-400",
      title: "Assets, Debts & Daily Equity Valuations",
      description:
        "Track cash, bank accounts, stocks, crypto, retirement, real estate, mortgages, and loans — with append-only valuation history, technical equity insights, and automatic daily market-close updates."
    },
    %{
      icon: :receipt,
      accent: "bg-amber-500/10 text-amber-600 dark:text-amber-400",
      title: "Daily Expenses & Pace Comparisons",
      description:
        "Log spending across 12 intuitive categories with per-day bar charts and automatic comparisons against the same days of the previous month."
    },
    %{
      icon: :shopping_cart,
      accent: "bg-violet-500/10 text-violet-600 dark:text-violet-400",
      title: "Smart Shopping & Unit Price Memory",
      description:
        "Organize store-linked shopping lists, reuse products, compare normalized prices per unit or weight (kg, g, lb, oz), and turn completed trips into expenses."
    },
    %{
      icon: :bell,
      accent: "bg-rose-500/10 text-rose-600 dark:text-rose-400",
      title: "Behavioral Nudges & Savings Goals",
      description:
        "Define a North Star savings goal, uncover high-vulnerability spending times from your own history, and track how much cash you rescue along the way."
    },
    %{
      icon: :chart_pie,
      accent: "bg-teal-500/10 text-teal-600 dark:text-teal-400",
      title: "Investor Profile & Yearly Review",
      description:
        "Evaluate financial capacity alongside risk tolerance to get a clear risk tier and target asset allocation — refreshed yearly to stay aligned with your life."
    }
  ]

  @steps [
    %{
      step: "01",
      title: "Establish your Investor Profile",
      description:
        "Complete a quick assessment of your time horizon, emergency cushion, and risk tolerance to set your baseline risk tier and target allocation."
    },
    %{
      step: "02",
      title: "Record holdings & daily spending",
      description:
        "Add your assets, debts, dated valuations, expenses, and shopping lists in their native currencies — Wanaka converts totals into your base currency."
    },
    %{
      step: "03",
      title: "Track progress & act on insights",
      description:
        "Watch your net worth trend over time, spot rising categories early, and use behavioral nudges to channel rescued cash toward your savings goal."
    }
  ]

  @security_points [
    %{
      title: "Zero bank password scraping",
      description:
        "You stay in full control. Wanaka never asks for your banking credentials or connects to third-party data brokers."
    },
    %{
      title: "Strict per-user isolation",
      description:
        "Every asset, valuation, expense, and shopping list is strictly scoped to your private account — no ads, no resale of financial data."
    },
    %{
      title: "Hardened session authentication",
      description:
        "Passwords are protected with bcrypt and sessions use HttpOnly, SameSite=Lax cookies with no auth tokens exposed to browser scripts."
    }
  ]

  @platforms [
    %{
      icon: :globe,
      name: "Web App",
      detail: "Full desktop & mobile browser dashboard with real-time LiveView updates, charts, and dark mode.",
      href: nil
    },
    %{
      icon: :globe,
      name: "Wanaka Equity Intelligence",
      detail: "Dedicated stock analysis companion at equities.wanaka.com.ar with candlestick charts, SEC filings, and AI company research.",
      href: "https://equities.wanaka.com.ar"
    },
    %{
      icon: :laptop,
      name: "iPhone, iPad & Mac",
      detail: "Native SwiftUI multiplatform app with offline support and instant sync.",
      href: nil
    },
    %{
      icon: :smartphone,
      name: "Android",
      detail: "Native Jetpack Compose app designed for phones and tablets.",
      href: nil
    }
  ]

  @allocation_segments [
    %{label: "Equities", pct: 55, color: "bg-brand-400"},
    %{label: "Fixed Income", pct: 25, color: "bg-sky-400"},
    %{label: "Alternatives", pct: 10, color: "bg-indigo-400"},
    %{label: "Cash", pct: 10, color: "bg-slate-400"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    is_signed_in = not is_nil(socket.assigns[:current_user])

    {:ok,
     assign(socket,
       page_title: "Wanaka Personal Financial",
       current_path: "/",
       is_signed_in: is_signed_in,
       cta_to: if(is_signed_in, do: "/overview", else: "/login"),
       cta_label: if(is_signed_in, do: "Go to Dashboard", else: "Sign in"),
       equities_url: @equities_url,
       nav_links: @nav_links,
       pillars: @pillars,
       features: @features,
       steps: @steps,
       security_points: @security_points,
       platforms: @platforms,
       allocation_segments: @allocation_segments,
       current_year: Date.utc_today().year
     )}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="min-h-screen bg-white text-slate-900 dark:bg-slate-950 dark:text-slate-100">
      <%!-- Top Navigation --%>
      <header class="sticky top-0 z-30 border-b border-slate-200/80 bg-white/80 backdrop-blur-lg dark:border-slate-800/80 dark:bg-slate-950/80">
        <div class="mx-auto flex h-16 max-w-6xl items-center justify-between gap-4 px-4 sm:px-6">
          <.link
            navigate="/"
            class="rounded-xl focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-500"
          >
            <.brand_logo />
          </.link>

          <nav class="hidden items-center gap-1 md:flex" aria-label="Homepage sections">
            <%= for item <- @nav_links do %>
              <a
                href={item.href}
                class="rounded-lg px-3 py-2 text-sm font-medium text-slate-600 transition-colors hover:bg-slate-100 hover:text-slate-900 dark:text-slate-300 dark:hover:bg-slate-900 dark:hover:text-white"
              >
                {item.label}
              </a>
            <% end %>
          </nav>

          <div class="flex items-center gap-2">
            <%= unless @is_signed_in do %>
              <a
                href="/register"
                class="hidden rounded-xl px-3.5 py-2 text-sm font-semibold text-slate-700 transition-colors hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-900 sm:inline-flex"
              >
                Create account
              </a>
            <% end %>
            <a
              href={@cta_to}
              class="inline-flex h-9 items-center justify-center gap-2 rounded-xl bg-gradient-to-r from-brand-500 to-sky-500 px-4 text-xs font-semibold text-white shadow-lg shadow-brand-500/25 transition-all duration-200 hover:shadow-brand-500/40 hover:brightness-110 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-500 focus-visible:ring-offset-2 sm:h-10 sm:text-sm dark:focus-visible:ring-offset-slate-950"
            >
              <span>{@cta_label}</span>
              <.arrow_right_icon class="size-4" />
            </a>
          </div>
        </div>
      </header>

      <main>
        <%!-- Hero Section --%>
        <section class="relative overflow-hidden border-b border-slate-100 dark:border-slate-900">
          <div
            aria-hidden="true"
            class="pointer-events-none absolute -left-40 -top-40 size-[32rem] rounded-full bg-brand-500/15 blur-3xl dark:bg-brand-500/20"
          />
          <div
            aria-hidden="true"
            class="pointer-events-none absolute -right-40 top-10 size-[30rem] rounded-full bg-sky-500/15 blur-3xl dark:bg-sky-500/15"
          />

          <div class="relative mx-auto grid max-w-6xl items-center gap-12 px-4 py-16 sm:px-6 sm:py-24 lg:grid-cols-12 lg:gap-10">
            <div class="lg:col-span-6">
              <div class="inline-flex items-center gap-2 rounded-full border border-brand-500/25 bg-brand-50 px-3.5 py-1 text-xs font-semibold text-brand-700 dark:border-brand-400/20 dark:bg-brand-500/10 dark:text-brand-400">
                <.sparkles_icon class="size-3.5" />
                <span>Private Personal Finance · Multi-Currency</span>
              </div>

              <h1 class="mt-6 text-4xl font-bold tracking-tight text-slate-900 sm:text-5xl lg:leading-[1.1] dark:text-white">
                See your entire financial picture,{" "}
                <span class="bg-gradient-to-r from-brand-600 to-sky-500 bg-clip-text text-transparent dark:from-brand-400 dark:to-sky-400">
                  clearly and privately.
                </span>
              </h1>

              <p class="mt-5 max-w-xl text-base leading-relaxed text-slate-600 sm:text-lg dark:text-slate-300">
                Wanaka Personal Financial brings your net worth, assets, debts, daily expenses,
                shopping prices, and investor risk profile together in one calm, ad-free workspace.
              </p>

              <div class="mt-8 flex flex-wrap items-center gap-3">
                <a
                  href={@cta_to}
                  class="inline-flex h-11 items-center justify-center gap-2 rounded-xl bg-gradient-to-r from-brand-500 to-sky-500 px-5 text-sm font-semibold text-white shadow-lg shadow-brand-500/25 transition-all duration-200 hover:shadow-brand-500/40 hover:brightness-110 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-500 focus-visible:ring-offset-2 dark:focus-visible:ring-offset-slate-950"
                >
                  <span>{if @is_signed_in, do: "Open your dashboard", else: "Sign in to your account"}</span>
                  <.arrow_right_icon class="size-4" />
                </a>
                <a
                  href="#how-it-works"
                  class="inline-flex h-11 items-center justify-center gap-2 rounded-xl border border-slate-200 bg-white px-5 text-sm font-semibold text-slate-700 transition-all duration-200 hover:bg-slate-50 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-500 focus-visible:ring-offset-2 dark:border-slate-800 dark:bg-slate-900 dark:text-slate-200 dark:hover:bg-slate-800 dark:focus-visible:ring-offset-slate-950"
                >
                  See how it works
                </a>
              </div>

              <div class="mt-8 flex flex-wrap items-center gap-x-6 gap-y-2 text-xs font-medium text-slate-500 dark:text-slate-400">
                <span class="inline-flex items-center gap-1.5">
                  <.shield_check_icon class="size-4 text-brand-600 dark:text-brand-400" />
                  No ads or data selling
                </span>
                <span class="inline-flex items-center gap-1.5">
                  <.lock_icon class="size-4 text-brand-600 dark:text-brand-400" />
                  HttpOnly session security
                </span>
                <span class="inline-flex items-center gap-1.5">
                  <.globe_icon class="size-4 text-brand-600 dark:text-brand-400" />
                  Web, Apple &amp; Android
                </span>
              </div>
            </div>

            <div class="lg:col-span-6">
              <.hero_dashboard_preview allocation_segments={@allocation_segments} />
            </div>
          </div>
        </section>

        <%!-- Core Pillars Strip --%>
        <section class="border-b border-slate-100 bg-slate-50/70 py-12 dark:border-slate-900 dark:bg-slate-900/40">
          <div class="mx-auto grid max-w-6xl gap-8 px-4 sm:px-6 md:grid-cols-3">
            <%= for pillar <- @pillars do %>
              <div class="space-y-1.5">
                <h2 class="text-base font-semibold text-slate-900 dark:text-white">
                  {pillar.title}
                </h2>
                <p class="text-sm leading-relaxed text-slate-600 dark:text-slate-400">
                  {pillar.description}
                </p>
              </div>
            <% end %>
          </div>
        </section>

        <%!-- Features Grid --%>
        <section id="features" class="scroll-mt-20 py-20 sm:py-24">
          <div class="mx-auto max-w-6xl px-4 sm:px-6">
            <div class="max-w-2xl">
              <p class="text-sm font-semibold text-brand-600 dark:text-brand-400">
                Built for real life
              </p>
              <h2 class="mt-2 text-3xl font-bold tracking-tight text-slate-900 sm:text-4xl dark:text-white">
                Everything you need to understand and grow your finances
              </h2>
              <p class="mt-3 text-base text-slate-600 dark:text-slate-400">
                From daily grocery runs to long-term portfolio allocation, every tool works together
                inside one unified model.
              </p>
            </div>

            <div class="mt-12 grid gap-6 sm:grid-cols-2 lg:grid-cols-3">
              <%= for feature <- @features do %>
                <article class="group rounded-2xl border border-slate-200 bg-white p-6 shadow-sm transition-all duration-200 hover:-translate-y-0.5 hover:border-brand-500/40 hover:shadow-md dark:border-slate-800 dark:bg-slate-900 dark:hover:border-brand-500/40">
                  <div class={["flex size-11 items-center justify-center rounded-xl", feature.accent]}>
                    <.feature_icon name={feature.icon} class="size-5" />
                  </div>
                  <h3 class="mt-5 text-lg font-semibold tracking-tight text-slate-900 dark:text-white">
                    {feature.title}
                  </h3>
                  <p class="mt-2 text-sm leading-relaxed text-slate-600 dark:text-slate-400">
                    {feature.description}
                  </p>
                </article>
              <% end %>
            </div>
          </div>
        </section>

        <%!-- Companion App Spotlight: Wanaka Equity Intelligence --%>
        <section id="equities" class="scroll-mt-20 pb-20 sm:pb-24">
          <div class="mx-auto max-w-6xl px-4 sm:px-6">
            <div class="relative overflow-hidden rounded-3xl border border-slate-800/80 bg-slate-950 p-7 text-white shadow-2xl sm:p-10">
              <div
                aria-hidden="true"
                class="pointer-events-none absolute -right-24 -top-24 size-80 rounded-full bg-brand-500/20 blur-3xl"
              />
              <div
                aria-hidden="true"
                class="pointer-events-none absolute -bottom-24 -left-24 size-80 rounded-full bg-sky-500/20 blur-3xl"
              />

              <div class="relative grid items-center gap-8 lg:grid-cols-12">
                <div class="lg:col-span-7">
                  <div class="inline-flex items-center gap-2 rounded-full border border-brand-400/30 bg-brand-500/15 px-3 py-1 text-xs font-semibold text-brand-300">
                    <.sparkles_icon class="size-3.5" />
                    <span>New Companion App · Same Wanaka Account</span>
                  </div>

                  <h2 class="mt-4 text-2xl font-bold tracking-tight text-white sm:text-3xl">
                    Go deeper on stocks with{" "}
                    <span class="bg-gradient-to-r from-brand-400 to-sky-400 bg-clip-text text-transparent">
                      Wanaka Equity Intelligence
                    </span>
                  </h2>

                  <p class="mt-3 max-w-2xl text-sm leading-relaxed text-slate-300 sm:text-base">
                    Dedicated stock &amp; equity analysis at{" "}
                    <a
                      href={@equities_url}
                      target="_blank"
                      rel="noopener noreferrer"
                      class="font-semibold text-brand-300 underline decoration-brand-400/50 underline-offset-2 hover:text-brand-200"
                    >
                      equities.wanaka.com.ar
                    </a>
                    — sharing your exact Wanaka holdings, Investor Profile, and login so every Buy,
                    Sell, or risk-profile update stays live-synced across both apps.
                  </p>

                  <div class="mt-6 flex flex-wrap items-center gap-3">
                    <a
                      href={@equities_url}
                      target="_blank"
                      rel="noopener noreferrer"
                      class="inline-flex h-11 items-center justify-center gap-2 rounded-xl bg-gradient-to-r from-brand-500 to-sky-500 px-5 text-sm font-semibold text-white shadow-lg shadow-brand-500/25 transition-all duration-200 hover:shadow-brand-500/40 hover:brightness-110"
                    >
                      <span>Open equities.wanaka.com.ar</span>
                      <.arrow_up_right_icon class="size-4" />
                    </a>
                  </div>
                </div>

                <div class="grid gap-3 sm:grid-cols-2 lg:col-span-5 lg:grid-cols-1">
                  <div class="rounded-2xl border border-white/10 bg-white/[0.04] p-4">
                    <p class="text-xs font-semibold text-brand-300">Interactive Financial Charts</p>
                    <p class="mt-1 text-xs leading-relaxed text-slate-300">
                      Candlesticks, volume, SMA 20/50/200, Bollinger Bands, RSI, MACD, cost basis,
                      and Buy/Sell trade markers.
                    </p>
                  </div>
                  <div class="rounded-2xl border border-white/10 bg-white/[0.04] p-4">
                    <p class="text-xs font-semibold text-sky-300">Agentic AI Company Research</p>
                    <p class="mt-1 text-xs leading-relaxed text-slate-300">
                      Claude &amp; Gemini agents analyze company fundamentals, SEC EDGAR filings,
                      news, and your Investor Profile for tailored Buy/Hold/Sell memos.
                    </p>
                  </div>
                  <div class="rounded-2xl border border-white/10 bg-white/[0.04] p-4 sm:col-span-2 lg:col-span-1">
                    <p class="text-xs font-semibold text-emerald-300">Live Portfolio &amp; Watchlist Sync</p>
                    <p class="mt-1 text-xs leading-relaxed text-slate-300">
                      Research any global ticker, track target entry prices, and record Buy/Sell
                      trades that immediately update your Wanaka net worth.
                    </p>
                  </div>
                </div>
              </div>
            </div>
          </div>
        </section>

        <%!-- How It Works --%>
        <section
          id="how-it-works"
          class="scroll-mt-20 border-y border-slate-100 bg-slate-50/70 py-20 sm:py-24 dark:border-slate-900 dark:bg-slate-900/40"
        >
          <div class="mx-auto max-w-6xl px-4 sm:px-6">
            <div class="mx-auto max-w-2xl text-center">
              <p class="text-sm font-semibold text-brand-600 dark:text-brand-400">
                How it works
              </p>
              <h2 class="mt-2 text-3xl font-bold tracking-tight text-slate-900 sm:text-4xl dark:text-white">
                A simple rhythm that keeps you on track
              </h2>
              <p class="mt-3 text-base text-slate-600 dark:text-slate-400">
                Start with a clear financial baseline, update balances and expenses in seconds, and
                let trends and nudges guide smarter habits.
              </p>
            </div>

            <div class="mt-14 grid gap-6 md:grid-cols-3">
              <%= for item <- @steps do %>
                <div class="relative rounded-2xl border border-slate-200 bg-white p-6 shadow-sm dark:border-slate-800 dark:bg-slate-900">
                  <span class="inline-flex size-10 items-center justify-center rounded-xl bg-gradient-to-br from-brand-500 to-sky-500 text-sm font-bold text-white shadow-md shadow-brand-500/20">
                    {item.step}
                  </span>
                  <h3 class="mt-5 text-lg font-semibold text-slate-900 dark:text-white">
                    {item.title}
                  </h3>
                  <p class="mt-2 text-sm leading-relaxed text-slate-600 dark:text-slate-400">
                    {item.description}
                  </p>
                </div>
              <% end %>
            </div>
          </div>
        </section>

        <%!-- Privacy/Security + Platforms --%>
        <section id="security" class="scroll-mt-20 py-20 sm:py-24">
          <div class="mx-auto grid max-w-6xl gap-8 px-4 sm:px-6 lg:grid-cols-12">
            <%!-- Security Card --%>
            <div class="rounded-3xl border border-slate-200 bg-white p-8 shadow-sm lg:col-span-7 dark:border-slate-800 dark:bg-slate-900">
              <div class="inline-flex items-center gap-2 rounded-full bg-brand-50 px-3 py-1 text-xs font-semibold text-brand-700 dark:bg-brand-500/10 dark:text-brand-400">
                <.shield_check_icon class="size-3.5" />
                <span>Privacy &amp; Security</span>
              </div>
              <h2 class="mt-4 text-2xl font-bold tracking-tight text-slate-900 sm:text-3xl dark:text-white">
                Your financial life belongs only to you
              </h2>
              <p class="mt-3 text-sm leading-relaxed text-slate-600 sm:text-base dark:text-slate-400">
                Wanaka is designed as a private personal finance service — never an ad network or
                credit-card lead generator.
              </p>

              <ul class="mt-7 space-y-4">
                <%= for point <- @security_points do %>
                  <li class="flex items-start gap-3">
                    <.check_circle_icon class="mt-0.5 size-5 shrink-0 text-brand-600 dark:text-brand-400" />
                    <div>
                      <p class="text-sm font-semibold text-slate-900 dark:text-white">
                        {point.title}
                      </p>
                      <p class="mt-0.5 text-sm text-slate-600 dark:text-slate-400">
                        {point.description}
                      </p>
                    </div>
                  </li>
                <% end %>
              </ul>
            </div>

            <%!-- Cross-Platform Card --%>
            <div
              id="platforms"
              class="scroll-mt-24 flex flex-col justify-between rounded-3xl border border-slate-200 bg-slate-50/80 p-8 shadow-sm lg:col-span-5 dark:border-slate-800 dark:bg-slate-900/70"
            >
              <div>
                <p class="text-sm font-semibold text-sky-600 dark:text-sky-400">
                  Everywhere you are
                </p>
                <h2 class="mt-2 text-2xl font-bold tracking-tight text-slate-900 dark:text-white">
                  One account across every screen
                </h2>
                <p class="mt-3 text-sm leading-relaxed text-slate-600 dark:text-slate-400">
                  Check your net worth on the web at your desk or log an expense on the go from our
                  native companion apps.
                </p>

                <div class="mt-6 space-y-4">
                  <%= for platform <- @platforms do %>
                    <div class="flex items-start gap-3.5 rounded-2xl border border-slate-200/80 bg-white p-4 dark:border-slate-800 dark:bg-slate-950/60">
                      <div class="flex size-10 shrink-0 items-center justify-center rounded-xl bg-sky-500/10 text-sky-600 dark:text-sky-400">
                        <.platform_icon name={platform.icon} class="size-5" />
                      </div>
                      <div>
                        <p class="text-sm font-semibold text-slate-900 dark:text-white">
                          <%= if platform.href do %>
                            <a
                              href={platform.href}
                              target="_blank"
                              rel="noopener noreferrer"
                              class="inline-flex items-center gap-1 hover:text-brand-600 dark:hover:text-brand-400"
                            >
                              <span>{platform.name}</span>
                              <.arrow_up_right_icon class="size-3.5" />
                            </a>
                          <% else %>
                            {platform.name}
                          <% end %>
                        </p>
                        <p class="mt-0.5 text-xs leading-relaxed text-slate-600 dark:text-slate-400">
                          {platform.detail}
                        </p>
                      </div>
                    </div>
                  <% end %>
                </div>
              </div>
            </div>
          </div>
        </section>

        <%!-- Bottom CTA Banner --%>
        <section class="pb-20 sm:pb-24">
          <div class="mx-auto max-w-6xl px-4 sm:px-6">
            <div class="relative overflow-hidden rounded-3xl bg-slate-950 px-6 py-12 text-center shadow-2xl sm:px-12 sm:py-16">
              <div
                aria-hidden="true"
                class="pointer-events-none absolute -left-24 -top-24 size-80 rounded-full bg-brand-500/30 blur-3xl"
              />
              <div
                aria-hidden="true"
                class="pointer-events-none absolute -bottom-24 -right-24 size-80 rounded-full bg-sky-500/25 blur-3xl"
              />

              <div class="relative mx-auto max-w-2xl">
                <h2 class="text-3xl font-bold tracking-tight text-white sm:text-4xl">
                  Ready to check in on your finances?
                </h2>
                <p class="mt-3 text-sm leading-relaxed text-slate-300 sm:text-base">
                  Sign in to review your net worth, log today&apos;s expenses, or check your
                  savings nudges.
                </p>
                <div class="mt-8 flex flex-wrap items-center justify-center gap-3">
                  <a
                    href={@cta_to}
                    class="inline-flex h-11 items-center justify-center gap-2 rounded-xl bg-gradient-to-r from-brand-500 to-sky-500 px-5 text-sm font-semibold text-white shadow-lg shadow-brand-500/25 transition-all duration-200 hover:shadow-brand-500/40 hover:brightness-110 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-500 focus-visible:ring-offset-2 focus-visible:ring-offset-slate-950"
                  >
                    <span>{if @is_signed_in, do: "Go to Dashboard", else: "Sign in to Wanaka"}</span>
                    <.arrow_right_icon class="size-4" />
                  </a>
                </div>
                <%= unless @is_signed_in do %>
                  <p class="mt-4 text-xs text-slate-400">
                    Private access — sign in with your existing Wanaka account or{" "}
                    <a href="/register" class="font-medium text-brand-400 underline-offset-2 hover:underline">
                      register with an invite code
                    </a>.
                  </p>
                <% end %>
              </div>
            </div>
          </div>
        </section>
      </main>

      <%!-- Footer --%>
      <footer class="border-t border-slate-200 bg-slate-50/70 py-10 dark:border-slate-800 dark:bg-slate-950">
        <div class="mx-auto flex max-w-6xl flex-col gap-6 px-4 sm:px-6 md:flex-row md:items-center md:justify-between">
          <div class="space-y-1.5">
            <.brand_logo compact_text />
            <p class="text-xs text-slate-500 dark:text-slate-400">
              Informational personal finance tracking — not financial advice.
            </p>
          </div>

          <div class="flex flex-wrap items-center gap-x-6 gap-y-2 text-sm text-slate-600 dark:text-slate-400">
            <%= for item <- @nav_links do %>
              <a
                href={item.href}
                class="transition-colors hover:text-slate-900 dark:hover:text-white"
              >
                {item.label}
              </a>
            <% end %>
            <a
              href={@equities_url}
              target="_blank"
              rel="noopener noreferrer"
              class="transition-colors hover:text-slate-900 dark:hover:text-white"
            >
              equities.wanaka.com.ar
            </a>
            <.link
              navigate="/privacy"
              class="transition-colors hover:text-slate-900 dark:hover:text-white"
            >
              Privacy Policy
            </.link>
            <.link
              navigate="/terms"
              class="transition-colors hover:text-slate-900 dark:hover:text-white"
            >
              Terms of Service
            </.link>
            <a
              href={@cta_to}
              class="font-semibold text-brand-600 transition-colors hover:text-brand-700 dark:text-brand-400 dark:hover:text-brand-300"
            >
              {@cta_label}
            </a>
          </div>
        </div>
        <div class="mx-auto mt-8 max-w-6xl border-t border-slate-200/70 px-4 pt-6 text-xs text-slate-500 sm:px-6 dark:border-slate-800/70 dark:text-slate-500">
          © {@current_year} Wanaka Personal Financial. All rights reserved.
        </div>
      </footer>
    </div>
    """
  end

  # ------------------------------------------------------------------ Subcomponents

  attr :compact_text, :boolean, default: false

  defp brand_logo(assigns) do
    ~H"""
    <div class="flex items-center gap-2.5">
      <div class="flex size-9 shrink-0 items-center justify-center rounded-xl bg-gradient-to-br from-brand-500 to-sky-500 shadow-lg shadow-brand-500/30">
        <.trending_up_icon class="size-5 text-white" />
      </div>
      <span class={[
        "font-semibold tracking-tight whitespace-nowrap text-slate-900 dark:text-white",
        if(@compact_text, do: "text-base", else: "text-base sm:text-lg")
      ]}>
        Wanaka Personal Financial
      </span>
    </div>
    """
  end

  attr :allocation_segments, :list, required: true

  defp hero_dashboard_preview(assigns) do
    ~H"""
    <div class="relative mx-auto w-full max-w-lg lg:max-w-none">
      <%!-- Ambient glow behind the preview card --%>
      <div
        aria-hidden="true"
        class="pointer-events-none absolute -inset-4 rounded-3xl bg-gradient-to-tr from-brand-500/20 via-sky-500/15 to-transparent blur-2xl"
      />

      <%!-- Main dark glass preview shell --%>
      <div class="relative overflow-hidden rounded-3xl border border-slate-800/80 bg-slate-950 p-6 text-white shadow-2xl shadow-slate-950/30 sm:p-7">
        <div
          aria-hidden="true"
          class="pointer-events-none absolute inset-0 opacity-[0.06]"
          style="background-image: linear-gradient(#fff 1px, transparent 1px), linear-gradient(90deg, #fff 1px, transparent 1px); background-size: 36px 36px;"
        />

        <%!-- Window chrome + currency pill --%>
        <div class="relative flex items-center justify-between gap-3 border-b border-white/10 pb-4">
          <div class="flex items-center gap-2">
            <span class="size-2.5 rounded-full bg-rose-400/80" aria-hidden="true" />
            <span class="size-2.5 rounded-full bg-amber-400/80" aria-hidden="true" />
            <span class="size-2.5 rounded-full bg-brand-400/80" aria-hidden="true" />
            <span class="ml-2 text-xs font-medium text-slate-400">Net Worth Overview</span>
          </div>
          <div class="flex items-center gap-1.5 rounded-full border border-white/10 bg-white/5 px-2.5 py-1 text-xs font-medium text-slate-300">
            <span>USD</span>
            <span class="text-slate-500">·</span>
            <span class="text-brand-400">1Y</span>
          </div>
        </div>

        <%!-- Net worth hero figure --%>
        <div class="relative mt-5 flex flex-wrap items-end justify-between gap-4">
          <div>
            <p class="text-xs font-medium uppercase tracking-wider text-slate-400">
              Total Net Worth
            </p>
            <p class="mt-1 text-3xl font-bold tracking-tight text-white sm:text-4xl">
              $142,860.40
            </p>
          </div>
          <span class="inline-flex items-center gap-1 rounded-full bg-brand-500/15 px-3 py-1 text-xs font-semibold text-brand-400 ring-1 ring-inset ring-brand-400/30">
            <.arrow_up_right_icon class="size-3.5" />
            +11.4% this year
          </span>
        </div>

        <%!-- Net worth area chart SVG --%>
        <div class="relative mt-5 rounded-2xl border border-white/10 bg-white/[0.03] p-4">
          <div class="mb-2 flex items-center justify-between text-[11px] text-slate-400">
            <span>Jan</span>
            <span>Apr</span>
            <span>Jul</span>
            <span>Oct</span>
            <span class="font-medium text-slate-200">Now</span>
          </div>
          <svg viewBox="0 0 360 100" class="h-24 w-full" aria-hidden="true">
            <defs>
              <linearGradient id="home-networth-fill" x1="0" x2="0" y1="0" y2="1">
                <stop offset="0%" stop-color="#10b981" stop-opacity="0.38" />
                <stop offset="100%" stop-color="#10b981" stop-opacity="0" />
              </linearGradient>
            </defs>
            <line x1="0" y1="25" x2="360" y2="25" stroke="rgba(255,255,255,0.06)" stroke-width="1" />
            <line x1="0" y1="55" x2="360" y2="55" stroke="rgba(255,255,255,0.06)" stroke-width="1" />
            <line x1="0" y1="85" x2="360" y2="85" stroke="rgba(255,255,255,0.06)" stroke-width="1" />
            <path
              d="M0 80 C36 74 58 62 92 65 S145 72 182 50 S238 30 278 36 S324 18 360 12 L360 100 L0 100 Z"
              fill="url(#home-networth-fill)"
            />
            <path
              d="M0 80 C36 74 58 62 92 65 S145 72 182 50 S238 30 278 36 S324 18 360 12"
              fill="none"
              stroke="#34d399"
              stroke-width="2.5"
              stroke-linecap="round"
            />
            <circle cx="360" cy="12" r="4" fill="#34d399" stroke="#020617" stroke-width="2" />
          </svg>
        </div>

        <%!-- 3-column summary metrics --%>
        <div class="relative mt-4 grid grid-cols-3 gap-2.5 sm:gap-3">
          <div class="rounded-xl border border-white/10 bg-white/[0.04] p-3">
            <p class="text-[11px] text-slate-400">Assets</p>
            <p class="mt-0.5 text-sm font-semibold text-white sm:text-base">$174,200</p>
            <p class="mt-0.5 text-[11px] text-brand-400">6 holdings</p>
          </div>
          <div class="rounded-xl border border-white/10 bg-white/[0.04] p-3">
            <p class="text-[11px] text-slate-400">Debts</p>
            <p class="mt-0.5 text-sm font-semibold text-white sm:text-base">$29,100</p>
            <p class="mt-0.5 text-[11px] text-sky-400">−4.2% QoQ</p>
          </div>
          <div class="rounded-xl border border-white/10 bg-white/[0.04] p-3">
            <p class="text-[11px] text-slate-400">Month spend</p>
            <p class="mt-0.5 text-sm font-semibold text-white sm:text-base">$2,240</p>
            <p class="mt-0.5 text-[11px] text-brand-400">−8% vs last mo</p>
          </div>
        </div>

        <%!-- Bottom mini-panels: Behavioral Nudge + Investor Profile --%>
        <div class="relative mt-4 grid gap-3 sm:grid-cols-2">
          <div class="flex items-start gap-3 rounded-xl border border-white/10 bg-white/[0.05] p-3.5">
            <div class="flex size-9 shrink-0 items-center justify-center rounded-lg bg-brand-500/20 text-brand-400">
              <.piggy_bank_icon class="size-4" />
            </div>
            <div class="min-w-0">
              <div class="flex items-center gap-1.5">
                <.feature_icon name={:bell} class="size-3 text-brand-400" />
                <p class="text-[11px] font-medium text-slate-400">Savings Nudge</p>
              </div>
              <p class="mt-0.5 truncate text-xs font-semibold text-white">
                $340 rescued this month
              </p>
              <p class="mt-0.5 text-[11px] text-slate-400">78% to Emergency Fund</p>
            </div>
          </div>

          <div class="flex items-start gap-3 rounded-xl border border-white/10 bg-white/[0.05] p-3.5">
            <div class="flex size-9 shrink-0 items-center justify-center rounded-lg bg-sky-500/20 text-sky-400">
              <.feature_icon name={:chart_pie} class="size-4" />
            </div>
            <div class="min-w-0 flex-1">
              <p class="text-[11px] font-medium text-slate-400">Investor Profile</p>
              <p class="mt-0.5 truncate text-xs font-semibold text-white">
                Balanced · Score 64
              </p>
              <div class="mt-2 flex h-1.5 w-full overflow-hidden rounded-full bg-white/10">
                <%= for seg <- @allocation_segments do %>
                  <div
                    class={seg.color}
                    style={"width: #{seg.pct}%"}
                    title={"#{seg.label}: #{seg.pct}%"}
                  />
                <% end %>
              </div>
            </div>
          </div>
        </div>
      </div>

      <%!-- Floating multi-currency badge --%>
      <div class="animate-float pointer-events-none absolute -right-4 -top-5 hidden items-center gap-2.5 rounded-xl border border-slate-200 bg-white px-3.5 py-2.5 shadow-xl dark:border-slate-800 dark:bg-slate-900 sm:flex">
        <div class="flex size-8 items-center justify-center rounded-lg bg-brand-500/15 text-brand-600 dark:text-brand-400">
          <.trending_up_icon class="size-4" />
        </div>
        <div>
          <p class="text-[11px] text-slate-500 dark:text-slate-400">Multi-currency</p>
          <p class="text-xs font-semibold text-slate-900 dark:text-white">USD · EUR · GBP +</p>
        </div>
      </div>
    </div>
    """
  end

  # ------------------------------------------------------------------ Inline SVG Icons (Lucide-style)

  attr :name, :atom, required: true
  attr :class, :string, default: "size-5"

  defp feature_icon(%{name: :dashboard} = assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <rect width="7" height="9" x="3" y="3" rx="1" />
      <rect width="7" height="5" x="14" y="3" rx="1" />
      <rect width="7" height="9" x="14" y="12" rx="1" />
      <rect width="7" height="5" x="3" y="16" rx="1" />
    </svg>
    """
  end

  defp feature_icon(%{name: :wallet} = assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <path d="M19 7V4a1 1 0 0 0-1-1H5a2 2 0 0 0 0 4h15a1 1 0 0 1 1 1v4h-3a2 2 0 0 0 0 4h3a1 1 0 0 0 1-1v-2a1 1 0 0 0-1-1" />
      <path d="M3 5v14a2 2 0 0 0 2 2h15a1 1 0 0 0 1-1v-4" />
    </svg>
    """
  end

  defp feature_icon(%{name: :receipt} = assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <path d="M4 2v20l2-1 2 1 2-1 2 1 2-1 2 1 2-1 2 1V2l-2 1-2-1-2 1-2-1-2 1-2-1-2 1Z" />
      <path d="M16 8h-6a2 2 0 1 0 0 4h4a2 2 0 1 1 0 4H8" />
      <path d="M12 17.5v-11" />
    </svg>
    """
  end

  defp feature_icon(%{name: :shopping_cart} = assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <circle cx="8" cy="21" r="1" />
      <circle cx="19" cy="21" r="1" />
      <path d="M2.05 2.05h2l2.66 12.42a2 2 0 0 0 2 1.58h9.78a2 2 0 0 0 1.95-1.57l1.65-7.43H5.12" />
    </svg>
    """
  end

  defp feature_icon(%{name: :bell} = assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <path d="M10.268 21a2 2 0 0 0 3.464 0" />
      <path d="M22 8c0-2.3-.8-4.3-2-6" />
      <path d="M3.262 15.326A1 1 0 0 0 4 17h16a1 1 0 0 0 .74-1.673C19.41 13.956 18 12.499 18 8A6 6 0 0 0 6 8c0 4.499-1.411 5.956-2.738 7.326" />
      <path d="M4 2C2.8 3.7 2 5.7 2 8" />
    </svg>
    """
  end

  defp feature_icon(%{name: :chart_pie} = assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <path d="M21 12c.552 0 1.005-.449.95-.998a10 10 0 0 0-8.953-8.951c-.55-.055-.998.398-.998.95v8a1 1 0 0 0 1 1z" />
      <path d="M21.21 15.89A10 10 0 1 1 8 2.83" />
    </svg>
    """
  end

  attr :name, :atom, required: true
  attr :class, :string, default: "size-5"

  defp platform_icon(%{name: :globe} = assigns), do: globe_icon(assigns)

  defp platform_icon(%{name: :laptop} = assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <path d="M20 16V7a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v9m16 0H4m16 0 1.28 2.55a1 1 0 0 1-.9 1.45H3.62a1 1 0 0 1-.9-1.45L4 16" />
    </svg>
    """
  end

  defp platform_icon(%{name: :smartphone} = assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <rect width="14" height="20" x="5" y="2" rx="2" ry="2" />
      <path d="M12 18h.01" />
    </svg>
    """
  end

  attr :class, :string, default: "size-4"

  defp arrow_right_icon(assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <path d="M5 12h14" />
      <path d="m12 5 7 7-7 7" />
    </svg>
    """
  end

  attr :class, :string, default: "size-4"

  defp arrow_up_right_icon(assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <path d="M7 7h10v10" />
      <path d="M7 17 17 7" />
    </svg>
    """
  end

  attr :class, :string, default: "size-4"

  defp trending_up_icon(assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <polyline points="22 7 13.5 15.5 8.5 10.5 2 17" />
      <polyline points="16 7 22 7 22 13" />
    </svg>
    """
  end

  attr :class, :string, default: "size-4"

  defp sparkles_icon(assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <path d="M9.937 15.5A2 2 0 0 0 8.5 14.063l-6.135-1.582a.5.5 0 0 1 0-.962L8.5 9.936A2 2 0 0 0 9.937 8.5l1.582-6.135a.5.5 0 0 1 .963 0L14.063 8.5A2 2 0 0 0 15.5 9.937l6.135 1.581a.5.5 0 0 1 0 .964L15.5 14.063a2 2 0 0 0-1.437 1.437l-1.582 6.135a.5.5 0 0 1-.963 0z" />
      <path d="M20 3v4" />
      <path d="M22 5h-4" />
      <path d="M4 17v2" />
      <path d="M5 18H3" />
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

  attr :class, :string, default: "size-4"

  defp lock_icon(assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <rect width="18" height="11" x="3" y="11" rx="2" ry="2" />
      <path d="M7 11V7a5 5 0 0 1 10 0v4" />
    </svg>
    """
  end

  attr :class, :string, default: "size-4"

  defp globe_icon(assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <circle cx="12" cy="12" r="10" />
      <path d="M12 2a14.5 14.5 0 0 0 0 20 14.5 14.5 0 0 0 0-20" />
      <path d="M2 12h20" />
    </svg>
    """
  end

  attr :class, :string, default: "size-5"

  defp check_circle_icon(assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <circle cx="12" cy="12" r="10" />
      <path d="m9 12 2 2 4-4" />
    </svg>
    """
  end

  attr :class, :string, default: "size-4"

  defp piggy_bank_icon(assigns) do
    ~H"""
    <svg class={@class} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <path d="M19 5c-1.5 0-2.8 1.4-3 2-3.5-1.5-11-.3-11 5 0 1.8 0 3 2 4.5V20h4v-2h3v2h4v-4c1-.5 1.7-1 2-2h2v-4h-2c0-1-.5-1.5-1-2V5z" />
      <path d="M2 9v1c0 1.1.9 2 2 2h1" />
      <path d="M16 11h.01" />
    </svg>
    """
  end
end
