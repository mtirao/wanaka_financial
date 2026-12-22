defmodule PersonalFinancialWeb.AuthLive do
  @moduledoc """
  Guest authentication pages: `/login`, `/register`, `/forgot-password`,
  `/reset-password`, and `/verify-email`.
  """
  use PersonalFinancialWeb, :live_view

  alias PersonalFinancial.Accounts

  @impl true
  def mount(params, _session, socket) do
    cfg = Accounts.auth_config()

    socket =
      socket
      |> assign(:auth_config, cfg)
      |> assign(:invite_prefill, Map.get(params, "invite", ""))
      |> assign(:token_param, Map.get(params, "token", ""))
      |> assign(:status_msg, nil)
      |> assign(:error_msg, nil)
      |> assign(:verified_ok, false)

    socket =
      case socket.assigns.live_action do
        :login ->
          assign(socket, page_title: "Sign in · Wanaka")

        :register ->
          assign(socket, page_title: "Create account · Wanaka")

        :forgot_password ->
          assign(socket, page_title: "Forgot password · Wanaka")

        :reset_password ->
          assign(socket, page_title: "Reset password · Wanaka")

        :verify_email ->
          token = Map.get(params, "token", "")

          socket = assign(socket, page_title: "Verify email · Wanaka")

          if token != "" and connected?(socket) do
            case Accounts.verify_email(token) do
              :ok ->
                assign(socket, verified_ok: true, status_msg: "Your email address has been verified. You can sign in now.")

              {:error, _, _, msg} ->
                assign(socket, error_msg: msg)
            end
          else
            socket
          end
      end

    {:ok, socket}
  end

  @impl true
  def handle_event("submit_forgot", %{"email" => email}, socket) do
    case Accounts.forgot_password(email) do
      :ok ->
        {:noreply,
         assign(socket,
           status_msg: "If an account exists for that email, we sent a password reset link.",
           error_msg: nil
         )}

      {:error, :validation, fields} ->
        {:noreply, assign(socket, error_msg: fields |> Map.values() |> Enum.join(". "), status_msg: nil)}
    end
  end

  def handle_event("submit_reset", %{"token" => token, "new_password" => pw}, socket) do
    case Accounts.reset_password(token, pw) do
      :ok ->
        {:noreply,
         socket
         |> put_flash(:info, "Password updated. Sign in with your new password.")
         |> push_navigate(to: "/login")}

      {:error, :validation, fields} ->
        {:noreply, assign(socket, error_msg: fields |> Map.values() |> Enum.join(". "))}

      {:error, _, _, msg} ->
        {:noreply, assign(socket, error_msg: msg)}
    end
  end

  def handle_event("submit_verify", %{"token" => token}, socket) do
    case Accounts.verify_email(token) do
      :ok ->
        {:noreply, assign(socket, verified_ok: true, status_msg: "Email verified! You can sign in now.", error_msg: nil)}

      {:error, _, _, msg} ->
        {:noreply, assign(socket, error_msg: msg, status_msg: nil)}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="flex min-h-screen flex-col items-center justify-center bg-slate-50 px-4 py-12 dark:bg-slate-950">
      <div class="w-full max-w-md">
        <div class="mb-6 flex justify-center">
          <.link navigate="/" class="flex items-center gap-2.5">
            <span class="flex size-10 items-center justify-center rounded-xl bg-gradient-to-br from-brand-500 to-sky-500 text-lg font-bold text-white shadow-sm">
              W
            </span>
            <span class="text-lg font-semibold tracking-tight text-slate-900 dark:text-white">
              Wanaka Personal Financial
            </span>
          </.link>
        </div>

        <div class="rounded-2xl border border-slate-200 bg-white p-6 shadow-sm dark:border-slate-800 dark:bg-slate-900 sm:p-8">
          <%= if @status_msg do %>
            <div class="mb-4 rounded-xl border border-emerald-200 bg-emerald-50 px-4 py-3 text-sm text-emerald-800 dark:border-emerald-900/60 dark:bg-emerald-950/40 dark:text-emerald-200">
              {@status_msg}
            </div>
          <% end %>

          <%= if @error_msg do %>
            <div class="mb-4 rounded-xl border border-rose-200 bg-rose-50 px-4 py-3 text-sm text-rose-800 dark:border-rose-900/60 dark:bg-rose-950/40 dark:text-rose-200">
              {@error_msg}
            </div>
          <% end %>

          <%= case @live_action do %>
            <% :login -> %>
              <h1 class="text-xl font-semibold text-slate-900 dark:text-white">Sign in</h1>
              <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">
                Enter your email or username and password.
              </p>

              <form action="/session/login" method="post" class="mt-6 space-y-4">
                <input type="hidden" name="_csrf_token" value={Plug.CSRFProtection.get_csrf_token()} />
                <div>
                  <label for="username" class="block text-sm font-medium text-slate-700 dark:text-slate-300">
                    Email or username
                  </label>
                  <input
                    id="username"
                    name="username"
                    type="text"
                    required
                    autocomplete="username"
                    class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2.5 text-sm text-slate-900 shadow-xs focus:border-brand-500 focus:outline-none focus:ring-2 focus:ring-brand-500/20 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                  />
                </div>
                <div>
                  <div class="flex items-center justify-between">
                    <label for="password" class="block text-sm font-medium text-slate-700 dark:text-slate-300">
                      Password
                    </label>
                    <.link navigate="/forgot-password" class="text-xs font-medium text-brand-600 hover:underline dark:text-brand-400">
                      Forgot password?
                    </.link>
                  </div>
                  <input
                    id="password"
                    name="password"
                    type="password"
                    required
                    autocomplete="current-password"
                    class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2.5 text-sm text-slate-900 shadow-xs focus:border-brand-500 focus:outline-none focus:ring-2 focus:ring-brand-500/20 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                  />
                </div>
                <label class="flex items-center gap-2 text-sm text-slate-600 dark:text-slate-400">
                  <input type="checkbox" name="remember_me" value="true" class="rounded border-slate-300 text-brand-600 focus:ring-brand-500" />
                  Keep me signed in for 30 days
                </label>
                <button
                  type="submit"
                  class="w-full rounded-xl bg-brand-600 px-4 py-2.5 text-sm font-semibold text-white shadow-xs transition-colors hover:bg-brand-700"
                >
                  Sign in
                </button>
              </form>

              <%= if @auth_config.registration_mode != :closed do %>
                <p class="mt-6 text-center text-sm text-slate-500 dark:text-slate-400">
                  Need an account?
                  <.link navigate="/register" class="font-semibold text-brand-600 hover:underline dark:text-brand-400">
                    Create one
                  </.link>
                </p>
              <% end %>

            <% :register -> %>
              <h1 class="text-xl font-semibold text-slate-900 dark:text-white">Create account</h1>
              <%= if @auth_config.registration_mode == :closed do %>
                <p class="mt-3 text-sm text-slate-600 dark:text-slate-400">
                  Self-service registration is currently closed.
                </p>
              <% else %>
                <form action="/session/register" method="post" class="mt-6 space-y-4">
                  <input type="hidden" name="_csrf_token" value={Plug.CSRFProtection.get_csrf_token()} />
                  <div>
                    <label for="email" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Email</label>
                    <input
                      id="email"
                      name="email"
                      type="email"
                      required
                      class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2.5 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                    />
                  </div>
                  <div>
                    <label for="password" class="block text-sm font-medium text-slate-700 dark:text-slate-300">
                      Password (min 8 chars)
                    </label>
                    <input
                      id="password"
                      name="password"
                      type="password"
                      minlength="8"
                      required
                      class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2.5 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                    />
                  </div>
                  <%= if @auth_config.registration_mode == :invite do %>
                    <div>
                      <label for="invite_code" class="block text-sm font-medium text-slate-700 dark:text-slate-300">
                        Invite code
                      </label>
                      <input
                        id="invite_code"
                        name="invite_code"
                        type="text"
                        required
                        value={@invite_prefill}
                        placeholder="WNK-XXXX-XXXX"
                        class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2.5 text-sm uppercase text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                      />
                    </div>
                  <% end %>
                  <button
                    type="submit"
                    class="w-full rounded-xl bg-brand-600 px-4 py-2.5 text-sm font-semibold text-white hover:bg-brand-700"
                  >
                    Create account
                  </button>
                  <p class="text-center text-xs text-slate-500 dark:text-slate-400">
                    By creating an account you agree to our
                    <a href="/terms" class="font-medium text-brand-600 hover:underline dark:text-brand-400">Terms of Service</a>
                    and
                    <a href="/privacy" class="font-medium text-brand-600 hover:underline dark:text-brand-400">Privacy Policy</a>.
                  </p>
                </form>
              <% end %>
              <p class="mt-6 text-center text-sm text-slate-500 dark:text-slate-400">
                Already have an account?
                <.link navigate="/login" class="font-semibold text-brand-600 hover:underline dark:text-brand-400">Sign in</.link>
              </p>

            <% :forgot_password -> %>
              <h1 class="text-xl font-semibold text-slate-900 dark:text-white">Reset password</h1>
              <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">
                Enter your email to receive a password reset link.
              </p>
              <form phx-submit="submit_forgot" class="mt-6 space-y-4">
                <div>
                  <label for="forgot_email" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Email</label>
                  <input
                    id="forgot_email"
                    name="email"
                    type="email"
                    required
                    class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2.5 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                  />
                </div>
                <button type="submit" class="w-full rounded-xl bg-brand-600 px-4 py-2.5 text-sm font-semibold text-white hover:bg-brand-700">
                  Send reset link
                </button>
              </form>
              <p class="mt-6 text-center text-sm">
                <.link navigate="/login" class="font-semibold text-brand-600 hover:underline dark:text-brand-400">Back to sign in</.link>
              </p>

            <% :reset_password -> %>
              <h1 class="text-xl font-semibold text-slate-900 dark:text-white">Choose a new password</h1>
              <form phx-submit="submit_reset" class="mt-6 space-y-4">
                <input type="hidden" name="token" value={@token_param} />
                <div>
                  <label for="new_password" class="block text-sm font-medium text-slate-700 dark:text-slate-300">
                    New password (min 8 chars)
                  </label>
                  <input
                    id="new_password"
                    name="new_password"
                    type="password"
                    minlength="8"
                    required
                    class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2.5 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                  />
                </div>
                <button type="submit" class="w-full rounded-xl bg-brand-600 px-4 py-2.5 text-sm font-semibold text-white hover:bg-brand-700">
                  Update password
                </button>
              </form>

            <% :verify_email -> %>
              <h1 class="text-xl font-semibold text-slate-900 dark:text-white">Verify email</h1>
              <%= if @verified_ok do %>
                <p class="mt-4">
                  <.link navigate="/login" class="inline-block w-full rounded-xl bg-brand-600 px-4 py-2.5 text-center text-sm font-semibold text-white hover:bg-brand-700">
                    Continue to sign in
                  </.link>
                </p>
              <% else %>
                <form phx-submit="submit_verify" class="mt-6 space-y-4">
                  <div>
                    <label for="verify_token" class="block text-sm font-medium text-slate-700 dark:text-slate-300">
                      Verification token
                    </label>
                    <input
                      id="verify_token"
                      name="token"
                      type="text"
                      value={@token_param}
                      required
                      class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2.5 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
                    />
                  </div>
                  <button type="submit" class="w-full rounded-xl bg-brand-600 px-4 py-2.5 text-sm font-semibold text-white hover:bg-brand-700">
                    Verify email
                  </button>
                </form>
              <% end %>
          <% end %>
        </div>

        <p class="mt-6 flex items-center justify-center gap-4 text-xs text-slate-400">
          <a href="/privacy" class="hover:text-slate-600 dark:hover:text-slate-200">Privacy Policy</a>
          <span aria-hidden="true">·</span>
          <a href="/terms" class="hover:text-slate-600 dark:hover:text-slate-200">Terms of Service</a>
        </p>
      </div>
    </div>
    """
  end
end
