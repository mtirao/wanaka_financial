defmodule EquityDashboardWeb.AuthLive do
  use EquityDashboardWeb, :live_view

  @impl true
  def mount(_params, _session, socket) do
    pf_url = Application.get_env(:equity_dashboard, :links, []) |> Keyword.get(:personal_financial_url, "http://localhost:4000")

    {:ok,
     socket
     |> assign(:page_title, "Sign in · Wanaka Equity Intelligence")
     |> assign(:personal_financial_url, pf_url)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="flex min-h-screen items-center justify-center px-4 py-12">
      <div class="w-full max-w-md space-y-6">
        <div class="text-center">
          <div class="mx-auto flex size-14 items-center justify-center rounded-2xl bg-gradient-to-br from-brand-500 to-sky-500 text-2xl font-bold text-white shadow-lg shadow-brand-500/20">
            W
          </div>
          <h1 class="mt-4 text-2xl font-bold tracking-tight text-slate-900 dark:text-white">
            Wanaka Equity Intelligence
          </h1>
          <p class="mt-1.5 text-sm text-slate-500 dark:text-slate-400">
            Sign in with your Wanaka Personal Financial account to analyze holdings and record Buy/Sell decisions.
          </p>
        </div>

        <div class="rounded-2xl border border-slate-200 bg-white p-6 shadow-sm dark:border-slate-800 dark:bg-slate-900">
          <form action="/session/login" method="post" class="space-y-4">
            <input type="hidden" name="_csrf_token" value={Plug.CSRFProtection.get_csrf_token()} />

            <div>
              <label for="login_username" class="block text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                Email or username
              </label>
              <input
                id="login_username"
                name="username"
                type="text"
                required
                autocomplete="username"
                placeholder="you@example.com"
                class={modal_input_class()}
              />
            </div>

            <div>
              <label for="login_password" class="block text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">
                Password
              </label>
              <input
                id="login_password"
                name="password"
                type="password"
                required
                autocomplete="current-password"
                class={modal_input_class()}
              />
            </div>

            <label class="flex items-center gap-2 text-sm text-slate-600 dark:text-slate-300">
              <input type="checkbox" name="remember_me" value="true" checked class="size-4 rounded border-slate-300 text-brand-600 focus:ring-brand-500" />
              Keep me signed in for 30 days
            </label>

            <button
              type="submit"
              class="w-full rounded-xl bg-gradient-to-r from-brand-600 to-sky-500 px-4 py-2.5 text-sm font-semibold text-white shadow-sm transition hover:opacity-95"
            >
              Sign in
            </button>
          </form>

          <p class="mt-5 text-center text-xs text-slate-500 dark:text-slate-400">
            Need an account? Create one in
            <a href={"#{@personal_financial_url}/register"} class="font-semibold text-brand-600 hover:underline dark:text-brand-400">
              Wanaka Personal Financial
            </a>
          </p>
        </div>
      </div>
    </div>
    """
  end
end
