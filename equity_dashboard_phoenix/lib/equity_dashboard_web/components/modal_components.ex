defmodule EquityDashboardWeb.ModalComponents do
  @moduledoc """
  Unified modal sheet components matching `.agents/skills/ui-designer/SKILL.md`.
  """
  use Phoenix.Component

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :subtitle, :string, default: nil
  attr :icon, :atom, default: :chart
  attr :tone, :atom, default: :brand, values: [:brand, :emerald, :amber, :rose, :sky]
  attr :size, :atom, default: :md, values: [:sm, :md, :lg, :xl]
  attr :on_close, :string, default: "close_modal"
  attr :form_id, :string, default: nil
  attr :form_submit, :string, default: nil
  attr :form_change, :string, default: nil
  slot :inner_block, required: true
  slot :footer

  def modal_sheet(assigns) do
    ~H"""
    <div
      id={@id}
      phx-window-keydown={@on_close}
      phx-key="escape"
      class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/60 p-4 backdrop-blur-sm"
      role="dialog"
      aria-modal="true"
      aria-labelledby={"#{@id}-title"}
    >
      <div class={[
        "flex max-h-[90vh] w-full flex-col overflow-hidden rounded-2xl border border-slate-200/90 bg-white shadow-2xl ring-1 ring-slate-950/5 dark:border-slate-800 dark:bg-slate-900 dark:ring-white/5",
        size_class(@size)
      ]}>
        <div class="flex shrink-0 items-start justify-between gap-4 border-b border-slate-100 bg-slate-50/70 px-6 py-4 dark:border-slate-800/80 dark:bg-slate-950/40">
          <div class="flex min-w-0 items-start gap-3.5">
            <div class={[
              "mt-0.5 flex size-10 shrink-0 items-center justify-center rounded-xl ring-1 ring-inset",
              tone_badge_class(@tone)
            ]}>
              <.modal_icon name={@icon} />
            </div>
            <div class="min-w-0">
              <h2
                id={"#{@id}-title"}
                class="truncate text-base font-semibold tracking-tight text-slate-900 dark:text-white"
              >
                {@title}
              </h2>
              <%= if @subtitle do %>
                <p class="mt-0.5 text-xs leading-relaxed text-slate-500 dark:text-slate-400">
                  {@subtitle}
                </p>
              <% end %>
            </div>
          </div>

          <button
            type="button"
            phx-click={@on_close}
            aria-label="Close dialog"
            class="flex size-8 shrink-0 items-center justify-center rounded-xl text-slate-400 transition-colors hover:bg-slate-200/70 hover:text-slate-700 focus:outline-none focus:ring-2 focus:ring-brand-500/30 dark:hover:bg-slate-800 dark:hover:text-slate-200"
          >
            <svg class="size-4" viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true">
              <path stroke-linecap="round" stroke-linejoin="round" d="M5 5l10 10M15 5L5 15" />
            </svg>
          </button>
        </div>

        <%= if @form_submit do %>
          <form
            id={@form_id}
            phx-submit={@form_submit}
            phx-change={@form_change}
            class="flex min-h-0 flex-1 flex-col overflow-hidden"
          >
            <div class="min-h-0 flex-1 space-y-5 overflow-y-auto px-6 py-5">
              {render_slot(@inner_block)}
            </div>

            <%= if @footer != [] do %>
              <div class="flex shrink-0 flex-wrap items-center justify-end gap-2.5 border-t border-slate-100 bg-slate-50/70 px-6 py-3.5 dark:border-slate-800/80 dark:bg-slate-950/40">
                {render_slot(@footer)}
              </div>
            <% end %>
          </form>
        <% else %>
          <div class="min-h-0 flex-1 space-y-5 overflow-y-auto px-6 py-5">
            {render_slot(@inner_block)}
          </div>

          <%= if @footer != [] do %>
            <div class="flex shrink-0 flex-wrap items-center justify-end gap-2.5 border-t border-slate-100 bg-slate-50/70 px-6 py-3.5 dark:border-slate-800/80 dark:bg-slate-950/40">
              {render_slot(@footer)}
            </div>
          <% end %>
        <% end %>
      </div>
    </div>
    """
  end

  attr :tone, :atom, default: :error, values: [:error, :warning, :success, :info]
  attr :message, :string, required: true

  def modal_alert(assigns) do
    ~H"""
    <div class={[
      "flex items-start gap-2.5 rounded-xl border px-3.5 py-2.5 text-sm leading-snug",
      alert_class(@tone)
    ]}>
      <span class="min-w-0 flex-1">{@message}</span>
    </div>
    """
  end

  def modal_input_class do
    "mt-1.5 block h-11 w-full rounded-xl border border-slate-300/90 bg-white px-3.5 text-sm leading-5 text-slate-900 shadow-2xs transition placeholder:text-slate-400 focus:border-brand-500 focus:outline-none focus:ring-2 focus:ring-brand-500/20 dark:border-slate-700 dark:bg-slate-950 dark:text-white dark:placeholder:text-slate-500 dark:focus:border-brand-400"
  end

  def modal_select_class, do: "wanaka-select " <> modal_input_class()

  def modal_textarea_class do
    "mt-1.5 block w-full rounded-xl border border-slate-300/90 bg-white px-3.5 py-2.5 text-sm leading-5 text-slate-900 shadow-2xs transition placeholder:text-slate-400 focus:border-brand-500 focus:outline-none focus:ring-2 focus:ring-brand-500/20 dark:border-slate-700 dark:bg-slate-950 dark:text-white dark:placeholder:text-slate-500 dark:focus:border-brand-400"
  end

  def modal_cancel_button_class do
    "rounded-xl border border-slate-300 bg-white px-4 py-2 text-sm font-medium text-slate-700 shadow-2xs transition hover:bg-slate-50 focus:outline-none focus:ring-2 focus:ring-slate-400/25 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-200 dark:hover:bg-slate-800"
  end

  def modal_primary_button_class do
    "inline-flex items-center justify-center gap-2 rounded-xl bg-brand-600 px-4 py-2 text-sm font-semibold text-white shadow-xs transition hover:bg-brand-700 focus:outline-none focus:ring-2 focus:ring-brand-500/35 disabled:opacity-50"
  end

  attr :name, :atom, required: true

  defp modal_icon(assigns) do
    ~H"""
    <%= case @name do %>
      <% :shield -> %>
        <svg class="size-5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" aria-hidden="true">
          <path stroke-linecap="round" stroke-linejoin="round" d="M9 12.75L11.25 15 15 9.75m-3-7.036A11.959 11.959 0 013.598 6 11.99 11.99 0 003 9.749c0 5.592 3.824 10.29 9 11.623 5.176-1.332 9-6.03 9-11.622 0-1.31-.21-2.571-.598-3.751h-.152c-3.196 0-6.1-1.248-8.25-3.285z" />
        </svg>
      <% :bookmark -> %>
        <svg class="size-5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" aria-hidden="true">
          <path stroke-linecap="round" stroke-linejoin="round" d="M17.593 3.322c1.1.128 1.907 1.077 1.907 2.185V21L12 17.25 4.5 21V5.507c0-1.108.806-2.057 1.907-2.185a48.507 48.507 0 0111.186 0z" />
        </svg>
      <% _ -> %>
        <svg class="size-5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" aria-hidden="true">
          <path stroke-linecap="round" stroke-linejoin="round" d="M2.25 18L9 11.25l4.306 4.307a11.95 11.95 0 015.814-5.519l2.74-1.22m0 0l-5.94-2.28m5.94 2.28l-2.28 5.941" />
        </svg>
    <% end %>
    """
  end

  defp size_class(:sm), do: "max-w-md"
  defp size_class(:md), do: "max-w-lg"
  defp size_class(:lg), do: "max-w-xl"
  defp size_class(:xl), do: "max-w-2xl"

  defp tone_badge_class(:brand),
    do: "bg-brand-50 text-brand-600 ring-brand-200/80 dark:bg-brand-500/15 dark:text-brand-400 dark:ring-brand-500/30"

  defp tone_badge_class(:emerald),
    do: "bg-emerald-50 text-emerald-600 ring-emerald-200/80 dark:bg-emerald-500/15 dark:text-emerald-400 dark:ring-emerald-500/30"

  defp tone_badge_class(:amber),
    do: "bg-amber-50 text-amber-600 ring-amber-200/80 dark:bg-amber-500/15 dark:text-amber-400 dark:ring-amber-500/30"

  defp tone_badge_class(:rose),
    do: "bg-rose-50 text-rose-600 ring-rose-200/80 dark:bg-rose-500/15 dark:text-rose-400 dark:ring-rose-500/30"

  defp tone_badge_class(:sky),
    do: "bg-sky-50 text-sky-600 ring-sky-200/80 dark:bg-sky-500/15 dark:text-sky-400 dark:ring-sky-500/30"

  defp alert_class(:error),
    do: "border-rose-200 bg-rose-50 text-rose-800 dark:border-rose-900/60 dark:bg-rose-950/40 dark:text-rose-200"

  defp alert_class(:warning),
    do: "border-amber-200 bg-amber-50 text-amber-900 dark:border-amber-900/60 dark:bg-amber-950/40 dark:text-amber-200"

  defp alert_class(:success),
    do: "border-emerald-200 bg-emerald-50 text-emerald-800 dark:border-emerald-500/30 dark:bg-emerald-500/15 dark:text-emerald-300"

  defp alert_class(:info),
    do: "border-sky-200 bg-sky-50 text-sky-800 dark:border-sky-900/60 dark:bg-sky-950/40 dark:text-sky-200"
end
