defmodule PersonalFinancialWeb.HomeLive do
  use PersonalFinancialWeb, :live_view

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assign(socket, page_title: "Wanaka Personal Financial", current_path: "/")}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="min-h-screen bg-gradient-to-b from-white via-emerald-50/40 to-slate-50 dark:from-slate-950 dark:via-slate-900 dark:to-slate-950">
      <div class="mx-auto max-w-6xl px-4 py-8 sm:px-6">
        <header class="flex items-center justify-between">
          <div class="flex items-center gap-2.5">
            <span class="flex size-9 items-center justify-center rounded-xl bg-gradient-to-br from-brand-500 to-sky-500 text-base font-bold text-white shadow-sm">
              W
            </span>
            <span class="text-base font-semibold tracking-tight text-slate-900 dark:text-white">
              Wanaka Personal Financial
            </span>
          </div>
          <div class="flex items-center gap-3">
            <%= if @current_user do %>
              <a
                href="/overview"
                class="rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white shadow-sm transition-colors hover:bg-brand-700"
              >
                Open dashboard
              </a>
            <% else %>
              <a
                href="/login"
                class="rounded-xl px-4 py-2 text-sm font-semibold text-slate-700 hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-800"
              >
                Sign in
              </a>
              <a
                href="/register"
                class="rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white shadow-sm transition-colors hover:bg-brand-700"
              >
                Get started
              </a>
            <% end %>
          </div>
        </header>

        <section class="mx-auto mt-16 max-w-3xl text-center sm:mt-24">
          <span class="inline-flex items-center rounded-full border border-brand-200 bg-brand-50 px-3 py-1 text-xs font-semibold text-brand-700 dark:border-brand-700/40 dark:bg-brand-700/20 dark:text-brand-400">
            Powered by Elixir · Phoenix LiveView · Swift · Kotlin
          </span>
          <h1 class="mt-6 text-4xl font-bold tracking-tight text-slate-900 dark:text-white sm:text-5xl">
            Clarity over your net worth, spending, and risk profile.
          </h1>
          <p class="mt-5 text-lg leading-relaxed text-slate-600 dark:text-slate-400">
            Track multi-currency assets, liabilities, dated valuations, daily spending, shopping price
            comparisons, behavioral nudges, and equity insights — synced seamlessly across Web, iPhone,
            iPad, macOS, and Android.
          </p>
          <div class="mt-8 flex flex-wrap justify-center gap-3">
            <%= if @current_user do %>
              <a
                href="/overview"
                class="rounded-xl bg-gradient-to-r from-brand-600 to-sky-600 px-6 py-3 text-sm font-semibold text-white shadow-sm hover:from-brand-700 hover:to-sky-700"
              >
                Go to Overview →
              </a>
            <% else %>
              <a
                href="/login"
                class="rounded-xl bg-gradient-to-r from-brand-600 to-sky-600 px-6 py-3 text-sm font-semibold text-white shadow-sm hover:from-brand-700 hover:to-sky-700"
              >
                Sign in to your account →
              </a>
            <% end %>
          </div>
        </section>

        <section class="mt-20 grid gap-5 sm:grid-cols-2 lg:grid-cols-3">
          <div class="rounded-2xl border border-slate-200 bg-white p-6 shadow-xs dark:border-slate-800 dark:bg-slate-900">
            <h2 class="text-base font-semibold text-slate-900 dark:text-white">Multi-Currency Net Worth</h2>
            <p class="mt-2 text-sm text-slate-600 dark:text-slate-400">
              Dated valuation histories across cash, equities, crypto, real estate, and debts converted with daily historical FX snapshots.
            </p>
          </div>
          <div class="rounded-2xl border border-slate-200 bg-white p-6 shadow-xs dark:border-slate-800 dark:bg-slate-900">
            <h2 class="text-base font-semibold text-slate-900 dark:text-white">Daily Spending & Nudges</h2>
            <p class="mt-2 text-sm text-slate-600 dark:text-slate-400">
              Month-over-month expense tracking, shopping lists with cross-store unit price comparisons, and behavioral savings nudges.
            </p>
          </div>
          <div class="rounded-2xl border border-slate-200 bg-white p-6 shadow-xs dark:border-slate-800 dark:bg-slate-900">
            <h2 class="text-base font-semibold text-slate-900 dark:text-white">Investor Profile & Equities</h2>
            <p class="mt-2 text-sm text-slate-600 dark:text-slate-400">
              Enforced annual risk-capacity assessments, target allocations, and technical BUY/HOLD/SELL equity signals with AI summaries.
            </p>
          </div>
        </section>

        <footer class="mt-20 flex flex-wrap items-center justify-between gap-4 border-t border-slate-200 pt-6 text-xs text-slate-500 dark:border-slate-800 dark:text-slate-400">
          <p>© {Date.utc_today().year} Wanaka Personal Financial. Informational tracking — not financial advice.</p>
          <div class="flex items-center gap-4">
            <.link navigate="/privacy" class="font-medium hover:text-slate-900 dark:hover:text-white">
              Privacy Policy
            </.link>
            <.link navigate="/terms" class="font-medium hover:text-slate-900 dark:hover:text-white">
              Terms of Service
            </.link>
          </div>
        </footer>
      </div>
    </div>
    """
  end
end
