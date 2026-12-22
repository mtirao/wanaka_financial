defmodule PersonalFinancialWeb.ProfileLive do
  @moduledoc """
  Profile & Account Settings LiveView (`/profile`):
  - Personal profile CRUD (`Profiles`),
  - Base currency preference (`Preferences`),
  - Change password & Sign out all devices (`Accounts`),
  - JSON account data export (`/api/account/export`),
  - Two-step password-confirmed account deletion (`Accounts`).
  """
  use PersonalFinancialWeb, :live_view

  alias PersonalFinancial.{Accounts, Events, Preferences, Profiles}
  alias PersonalFinancial.Equities.Service, as: EquityService
  alias PersonalFinancialWeb.Format

  @impl true
  def mount(_params, _session, socket) do
    uid = socket.assigns.current_user.user_id
    if connected?(socket), do: Events.subscribe(uid)
    prefs = Preferences.get_preferences(uid)

    {:ok,
     socket
     |> assign(:page_title, "Profile & Account · Wanaka")
     |> assign(:current_path, "/profile")
     |> assign(:equity_ai_provider, prefs.equityAiProvider)
     |> assign(:equity_ai_model, prefs.equityAiModel || "")
     |> assign(:ai_catalog, EquityService.provider_catalog())
     |> assign(:profile_error, nil)
     |> assign(:password_error, nil)
     |> assign(:delete_token, nil)
     |> assign(:delete_error, nil)}
  end

  @impl true
  def handle_info({:user_event, event}, socket)
      when event in [:profile_changed, :preferences_changed] do
    uid = socket.assigns.current_user.user_id
    prof = Profiles.get_profile(uid)
    name = Format.display_name(prof, socket.assigns.current_user.username)
    prefs = Preferences.get_preferences(uid)

    {:noreply,
     socket
     |> assign(:profile, prof)
     |> assign(:display_name, name)
     |> assign(:initials, Format.initials_of(name))
     |> assign(:base_currency, prefs.baseCurrency)
     |> assign(:equity_ai_provider, prefs.equityAiProvider)
     |> assign(:equity_ai_model, prefs.equityAiModel || "")
     |> assign(:ai_catalog, EquityService.provider_catalog())}
  end

  def handle_info({:user_event, _}, socket), do: {:noreply, socket}

  @impl true
  def handle_event("save_profile", params, socket) do
    uid = socket.assigns.current_user.user_id

    payload = %{
      "firstname" => params["firstname"] || "",
      "lastname" => params["lastname"] || "",
      "email" => params["email"] || "",
      "cellphone" => params["cellphone"] || "",
      "phone" => params["phone"] || "",
      "gender" => params["gender"] || "",
      "address" => params["address"] || "",
      "city" => params["city"] || ""
    }

    res =
      if is_nil(socket.assigns.profile) do
        Profiles.create_profile(uid, payload)
      else
        Profiles.update_profile(uid, payload)
      end

    case res do
      :ok ->
        prof = Profiles.get_profile(uid)
        name = Format.display_name(prof, socket.assigns.current_user.username)

        {:noreply,
         socket
         |> assign(profile: prof, display_name: name, initials: Format.initials_of(name), profile_error: nil)
         |> put_flash(:info, "Profile saved.")}

      {:error, :validation, fields} ->
        {:noreply, assign(socket, :profile_error, Enum.map_join(fields, " · ", fn {k, v} -> "#{k}: #{v}" end))}

      {:error, :bad_request, msg} ->
        {:noreply, assign(socket, :profile_error, msg)}

      {:error, _, _, msg} ->
        {:noreply, assign(socket, :profile_error, msg)}
    end
  end

  def handle_event("save_preferences", %{"base_currency" => curr}, socket) do
    uid = socket.assigns.current_user.user_id

    case Preferences.patch_preferences(uid, %{"baseCurrency" => curr}) do
      {:ok, %{baseCurrency: saved}} ->
        {:noreply, socket |> assign(:base_currency, saved) |> put_flash(:info, "Base currency updated to #{saved}.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Could not update base currency.")}
    end
  end

  def handle_event("save_ai_preferences", params, socket) do
    uid = socket.assigns.current_user.user_id
    provider = Map.get(params, "equity_ai_provider", socket.assigns.equity_ai_provider)

    # Reset model override to server default if switching providers via the provider dropdown
    model =
      if provider != socket.assigns.equity_ai_provider do
        nil
      else
        case String.trim(Map.get(params, "equity_ai_model", "")) do
          "" -> nil
          val -> val
        end
      end

    case Preferences.patch_preferences(uid, %{
           "equityAiProvider" => provider,
           "equityAiModel" => model
         }) do
      {:ok, prefs} ->
        active_meta = Enum.find(socket.assigns.ai_catalog, &(&1.id == prefs.equityAiProvider))
        label = (active_meta && active_meta.label) || prefs.equityAiProvider

        {:noreply,
         socket
         |> assign(:equity_ai_provider, prefs.equityAiProvider)
         |> assign(:equity_ai_model, prefs.equityAiModel || "")
         |> put_flash(:info, "Equity AI engine updated to #{label}.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Could not update Equity AI preference.")}
    end
  end

  def handle_event("change_password", %{"current_password" => cur, "new_password" => new_pw}, socket) do
    uid = socket.assigns.current_user.user_id

    case Accounts.change_password(uid, cur, new_pw) do
      :ok ->
        {:noreply,
         socket
         |> put_flash(:info, "Password changed. Please sign in again.")
         |> redirect(to: "/login")}

      {:error, :validation, fields} ->
        {:noreply, assign(socket, :password_error, Enum.map_join(fields, " · ", fn {k, v} -> "#{k}: #{v}" end))}

      _ ->
        {:noreply, assign(socket, :password_error, "Could not update password.")}
    end
  end

  def handle_event("logout_all", _params, socket) do
    uid = socket.assigns.current_user.user_id
    Accounts.logout_all(uid)

    {:noreply,
     socket
     |> put_flash(:info, "Signed out of all devices.")
     |> redirect(to: "/login")}
  end

  def handle_event("request_delete_token", %{"password" => pw}, socket) do
    uid = socket.assigns.current_user.user_id

    case Accounts.request_delete_confirmation(uid, pw) do
      {:ok, %{confirmationToken: tok}} ->
        {:noreply, assign(socket, delete_token: tok, delete_error: nil)}

      {:error, :validation, fields} ->
        {:noreply, assign(socket, delete_error: Enum.map_join(fields, " · ", fn {k, v} -> "#{k}: #{v}" end))}

      _ ->
        {:noreply, assign(socket, delete_error: "Password confirmation failed.")}
    end
  end

  def handle_event("cancel_delete", _params, socket) do
    {:noreply, assign(socket, delete_token: nil, delete_error: nil)}
  end

  def handle_event("confirm_delete_account", _params, socket) do
    uid = socket.assigns.current_user.user_id

    case Accounts.delete_account(uid, socket.assigns.delete_token) do
      :ok ->
        {:noreply,
         socket
         |> put_flash(:info, "Your account and all associated data have been permanently deleted.")
         |> redirect(to: "/")}

      {:error, _, _, msg} ->
        {:noreply, assign(socket, delete_error: msg, delete_token: nil)}
    end
  end

  defp field(nil, _key), do: ""
  defp field(profile, key), do: Map.get(profile, key) || ""

  @impl true
  def render(assigns) do
    ~H"""
    <div class="mx-auto max-w-3xl space-y-6">
      <div>
        <h1 class="text-2xl font-bold tracking-tight text-slate-900 dark:text-white">Profile & Account</h1>
        <p class="mt-0.5 text-sm text-slate-500 dark:text-slate-400">
          Signed in as <strong class="text-slate-700 dark:text-slate-200">{@current_user.username}</strong>
        </p>
      </div>

      <!-- Personal Profile -->
      <div class="rounded-2xl border border-slate-200 bg-white p-6 shadow-xs dark:border-slate-800 dark:bg-slate-900">
        <h2 class="text-base font-semibold text-slate-900 dark:text-white">Personal details</h2>
        <%= if @profile_error do %>
          <div class="mt-4 rounded-xl border border-rose-200 bg-rose-50 px-4 py-3 text-sm text-rose-800 dark:border-rose-900/60 dark:bg-rose-950/40 dark:text-rose-200">{@profile_error}</div>
        <% end %>

        <form phx-submit="save_profile" class="mt-5 space-y-4">
          <div class="grid gap-4 sm:grid-cols-2">
            <div>
              <label for="prof_first" class="block text-sm font-medium text-slate-700 dark:text-slate-300">First name</label>
              <input id="prof_first" name="firstname" type="text" value={field(@profile, :first_name)} class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white" />
            </div>
            <div>
              <label for="prof_last" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Last name</label>
              <input id="prof_last" name="lastname" type="text" value={field(@profile, :last_name)} class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white" />
            </div>
          </div>

          <div class="grid gap-4 sm:grid-cols-2">
            <div>
              <label for="prof_email" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Contact email</label>
              <input id="prof_email" name="email" type="email" value={field(@profile, :email)} class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white" />
            </div>
            <div>
              <label for="prof_cell" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Mobile phone</label>
              <input id="prof_cell" name="cellphone" type="text" value={field(@profile, :cell_phone)} class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white" />
            </div>
          </div>

          <div class="grid gap-4 sm:grid-cols-3">
            <div>
              <label for="prof_phone" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Phone</label>
              <input id="prof_phone" name="phone" type="text" value={field(@profile, :phone)} class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white" />
            </div>
            <div>
              <label for="prof_gender" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Gender</label>
              <input id="prof_gender" name="gender" type="text" value={field(@profile, :gender)} class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white" />
            </div>
            <div>
              <label for="prof_city" class="block text-sm font-medium text-slate-700 dark:text-slate-300">City</label>
              <input id="prof_city" name="city" type="text" value={field(@profile, :city)} class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white" />
            </div>
          </div>

          <div>
            <label for="prof_addr" class="block text-sm font-medium text-slate-700 dark:text-slate-300">Address</label>
            <input id="prof_addr" name="address" type="text" value={field(@profile, :address)} class="mt-1.5 w-full rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white" />
          </div>

          <div class="flex justify-end">
            <button type="submit" class="rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white hover:bg-brand-700">
              Save profile
            </button>
          </div>
        </form>
      </div>

      <!-- Preferences & Export -->
      <div class="grid gap-6 sm:grid-cols-2">
        <div class="rounded-2xl border border-slate-200 bg-white p-6 shadow-xs dark:border-slate-800 dark:bg-slate-900">
          <h2 class="text-base font-semibold text-slate-900 dark:text-white">Display currency</h2>
          <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">Used for net worth totals and cross-currency charts.</p>
          <form id="profile-currency-form" phx-change="save_preferences" class="mt-4">
            <select name="base_currency" class="w-full rounded-xl border border-slate-300 bg-white px-3 py-2 text-sm font-medium text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white">
              <%= for curr <- supported_currencies() do %>
                <option value={curr} selected={curr == @base_currency}>{curr}</option>
              <% end %>
            </select>
          </form>
        </div>

        <div class="rounded-2xl border border-slate-200 bg-white p-6 shadow-xs dark:border-slate-800 dark:bg-slate-900">
          <h2 class="text-base font-semibold text-slate-900 dark:text-white">Data &amp; privacy</h2>
          <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">Download a complete JSON backup of your account, holdings, expenses, shopping, and nudges.</p>
          <div class="mt-4 flex flex-wrap items-center gap-3">
            <a
              href="/api/account/export"
              download
              class="inline-block rounded-xl border border-slate-300 px-4 py-2 text-sm font-semibold text-slate-700 hover:bg-slate-50 dark:border-slate-700 dark:text-slate-200 dark:hover:bg-slate-800"
            >
              Download JSON export
            </a>
          </div>
          <div class="mt-4 flex items-center gap-4 text-xs text-slate-500 dark:text-slate-400">
            <a href="/privacy" class="font-medium text-brand-600 hover:underline dark:text-brand-400">Privacy Policy</a>
            <span aria-hidden="true">·</span>
            <a href="/terms" class="font-medium text-brand-600 hover:underline dark:text-brand-400">Terms of Service</a>
          </div>
        </div>
      </div>

      <!-- Equity AI Narrative Engine -->
      <% active_ai = Enum.find(@ai_catalog, &(&1.id == @equity_ai_provider)) || hd(@ai_catalog) %>
      <div class="rounded-2xl border border-slate-200 bg-white p-6 shadow-xs dark:border-slate-800 dark:bg-slate-900">
        <div class="flex flex-wrap items-center justify-between gap-2">
          <div>
            <h2 class="text-base font-semibold text-slate-900 dark:text-white">Equity AI narrative engine</h2>
            <p class="mt-0.5 text-xs text-slate-500 dark:text-slate-400">
              Choose which AI provider writes the plain-language narrative in Equity Insights.
            </p>
          </div>
          <%= if active_ai.configured? do %>
            <span class="rounded-full bg-brand-50 px-2.5 py-0.5 text-xs font-semibold text-brand-700 dark:bg-brand-500/15 dark:text-brand-300">
              {active_ai.env_var} configured
            </span>
          <% else %>
            <span class="rounded-full bg-amber-50 px-2.5 py-0.5 text-xs font-semibold text-amber-800 dark:bg-amber-500/15 dark:text-amber-300">
              Set {active_ai.env_var} on server
            </span>
          <% end %>
        </div>

        <form id="profile-ai-form" phx-change="save_ai_preferences" class="mt-4 grid gap-4 sm:grid-cols-2">
          <div>
            <label for="equity_ai_provider" class="block text-xs font-medium text-slate-600 dark:text-slate-400">
              Provider
            </label>
            <select
              id="equity_ai_provider"
              name="equity_ai_provider"
              class="mt-1 w-full rounded-xl border border-slate-300 bg-white px-3 py-2 text-sm font-medium text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
            >
              <%= for item <- @ai_catalog do %>
                <option value={item.id} selected={item.id == @equity_ai_provider}>{item.label}</option>
              <% end %>
            </select>
            <p class="mt-1.5 text-xs text-slate-500 dark:text-slate-400">
              {active_ai.description}
            </p>
          </div>

          <div>
            <label for="equity_ai_model" class="block text-xs font-medium text-slate-600 dark:text-slate-400">
              Model
            </label>
            <select
              id="equity_ai_model"
              name="equity_ai_model"
              class="mt-1 w-full rounded-xl border border-slate-300 bg-white px-3 py-2 text-sm font-medium text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white"
            >
              <option value="" selected={@equity_ai_model == ""}>
                Server default ({active_ai.default_model})
              </option>
              <%= for model <- active_ai.models do %>
                <option value={model} selected={model == @equity_ai_model}>{model}</option>
              <% end %>
            </select>
            <p class="mt-1.5 text-xs text-slate-500 dark:text-slate-400">
              Stored per user in <code class="font-mono text-[11px]">preferences</code> — switches take effect immediately.
            </p>
          </div>
        </form>
      </div>

      <!-- Security: Password & Sessions -->
      <div class="rounded-2xl border border-slate-200 bg-white p-6 shadow-xs dark:border-slate-800 dark:bg-slate-900">
        <div class="flex flex-wrap items-center justify-between gap-3">
          <h2 class="text-base font-semibold text-slate-900 dark:text-white">Security & sessions</h2>
          <button
            type="button"
            phx-click="logout_all"
            data-confirm="Sign out all active sessions on every device?"
            class="rounded-xl border border-slate-300 px-3.5 py-1.5 text-xs font-semibold text-slate-700 hover:bg-slate-50 dark:border-slate-700 dark:text-slate-200 dark:hover:bg-slate-800"
          >
            Sign out all devices
          </button>
        </div>

        <%= if @password_error do %>
          <div class="mt-4 rounded-xl border border-rose-200 bg-rose-50 px-4 py-3 text-sm text-rose-800 dark:border-rose-900/60 dark:bg-rose-950/40 dark:text-rose-200">{@password_error}</div>
        <% end %>

        <form phx-submit="change_password" class="mt-4 grid gap-4 sm:grid-cols-3">
          <div>
            <label for="cur_pw" class="block text-xs font-medium text-slate-600 dark:text-slate-400">Current password</label>
            <input id="cur_pw" name="current_password" type="password" required class="mt-1 w-full rounded-xl border border-slate-300 bg-white px-3 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white" />
          </div>
          <div>
            <label for="new_pw" class="block text-xs font-medium text-slate-600 dark:text-slate-400">New password (min 8 chars)</label>
            <input id="new_pw" name="new_password" type="password" minlength="8" required class="mt-1 w-full rounded-xl border border-slate-300 bg-white px-3 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-white" />
          </div>
          <div class="flex items-end">
            <button type="submit" class="w-full rounded-xl bg-slate-900 px-4 py-2 text-sm font-semibold text-white hover:bg-slate-800 dark:bg-brand-600 dark:hover:bg-brand-700">
              Update password
            </button>
          </div>
        </form>
      </div>

      <!-- Danger Zone: Two-Step Account Deletion -->
      <div class="rounded-2xl border border-rose-200 bg-rose-50/40 p-6 dark:border-rose-900/60 dark:bg-rose-950/20">
        <h2 class="text-base font-semibold text-rose-700 dark:text-rose-300">Danger zone</h2>
        <p class="mt-1 text-xs text-rose-700/80 dark:text-rose-300/80">
          Permanently delete your account and all financial records. This action cannot be undone.
        </p>

        <%= if @delete_error do %>
          <div class="mt-3 rounded-xl border border-rose-300 bg-rose-100 px-3.5 py-2 text-sm text-rose-900 dark:border-rose-800 dark:bg-rose-950 dark:text-rose-200">{@delete_error}</div>
        <% end %>

        <%= if is_nil(@delete_token) do %>
          <form phx-submit="request_delete_token" class="mt-4 flex flex-wrap items-end gap-3">
            <div class="min-w-56 flex-1">
              <label for="del_pw" class="block text-xs font-medium text-rose-700 dark:text-rose-300">Confirm password to continue</label>
              <input id="del_pw" name="password" type="password" required class="mt-1 w-full rounded-xl border border-rose-300 bg-white px-3 py-2 text-sm text-slate-900 dark:border-rose-800 dark:bg-slate-950 dark:text-white" />
            </div>
            <button type="submit" class="rounded-xl border border-rose-300 bg-white px-4 py-2 text-sm font-semibold text-rose-700 hover:bg-rose-50 dark:border-rose-800 dark:bg-slate-950 dark:text-rose-300">
              Request account deletion
            </button>
          </form>
        <% else %>
          <div class="mt-4 flex flex-wrap items-center justify-between gap-3 rounded-xl border border-rose-300 bg-white p-4 dark:border-rose-800 dark:bg-slate-950">
            <p class="text-sm font-medium text-rose-700 dark:text-rose-300">
              Password verified. Click below to permanently erase your account.
            </p>
            <div class="flex items-center gap-2">
              <button type="button" phx-click="cancel_delete" class="rounded-xl border border-slate-300 px-3.5 py-2 text-xs font-medium text-slate-700 dark:border-slate-700 dark:text-slate-300">
                Cancel
              </button>
              <button type="button" phx-click="confirm_delete_account" class="rounded-xl bg-rose-600 px-4 py-2 text-xs font-semibold text-white hover:bg-rose-700">
                Permanently delete account
              </button>
            </div>
          </div>
        <% end %>
      </div>
    </div>
    """
  end
end
