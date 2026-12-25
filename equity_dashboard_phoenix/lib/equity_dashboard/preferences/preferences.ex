defmodule EquityDashboard.Preferences do
  @moduledoc """
  Reads and updates the shared Wanaka `preferences` table (`base_currency`,
  `equity_ai_provider`, `equity_ai_model`).
  """
  alias EquityDashboard.{Events, Repo, Validation}
  alias EquityDashboard.Preferences.Preference

  @default_currency "USD"
  @valid_providers ~w(anthropic gemini antigravity)

  def valid_providers, do: @valid_providers

  def get_preferences(user_id) when is_binary(user_id) do
    case Repo.get(Preference, user_id) do
      nil ->
        %{
          base_currency: @default_currency,
          equity_ai_provider: default_provider(),
          equity_ai_model: nil,
          updated_at: nil
        }

      %Preference{} = p ->
        %{
          base_currency: p.base_currency || @default_currency,
          equity_ai_provider: p.equity_ai_provider || default_provider(),
          equity_ai_model: p.equity_ai_model,
          updated_at: p.updated_at
        }
    end
  end

  def update_preferences(user_id, attrs) when is_binary(user_id) and is_map(attrs) do
    current = get_preferences(user_id)
    currency = Map.get(attrs, :base_currency) || Map.get(attrs, "base_currency") || current.base_currency
    provider = Map.get(attrs, :equity_ai_provider) || Map.get(attrs, "equity_ai_provider") || current.equity_ai_provider

    model =
      cond do
        Map.has_key?(attrs, :equity_ai_model) -> Validation.normalize_optional(attrs[:equity_ai_model])
        Map.has_key?(attrs, "equity_ai_model") -> Validation.normalize_optional(attrs["equity_ai_model"])
        true -> current.equity_ai_model
      end

    cond do
      not Validation.valid_currency?(currency) ->
        {:error, "Base currency must be a 3-letter ISO code (e.g. USD, EUR)."}

      provider not in @valid_providers ->
        {:error, "AI provider must be one of: anthropic, gemini, antigravity."}

      not is_nil(model) and String.length(model) > 80 ->
        {:error, "AI model name must be at most 80 characters."}

      true ->
        now = DateTime.utc_now()
        up_currency = String.upcase(String.trim(currency))

        row = %Preference{
          user_id: user_id,
          base_currency: up_currency,
          equity_ai_provider: provider,
          equity_ai_model: model,
          updated_at: now
        }

        Repo.insert!(row,
          on_conflict: [
            set: [
              base_currency: up_currency,
              equity_ai_provider: provider,
              equity_ai_model: model,
              updated_at: now
            ]
          ],
          conflict_target: :user_id
        )

        Events.broadcast(user_id, :preferences_changed)
        {:ok, get_preferences(user_id)}
    end
  end

  def default_provider do
    ai_cfg = Application.get_env(:equity_dashboard, :ai, [])
    prov = Keyword.get(ai_cfg, :default_provider, "anthropic")
    if prov in @valid_providers, do: prov, else: "anthropic"
  end

  def resolved_ai_engine(user_id) when is_binary(user_id) do
    prefs = get_preferences(user_id)
    ai_cfg = Application.get_env(:equity_dashboard, :ai, [])
    provider = prefs.equity_ai_provider

    {label, default_model} =
      case provider do
        "gemini" -> {"Google Gemini", Keyword.get(ai_cfg, :gemini_model, "gemini-2.5-pro")}
        "antigravity" -> {"Antigravity Agent", Keyword.get(ai_cfg, :antigravity_agent, "antigravity-preview-09-2026")}
        _ -> {"Anthropic Claude", Keyword.get(ai_cfg, :anthropic_model, "claude-sonnet-4-6")}
      end

    %{
      provider: provider,
      label: label,
      model: prefs.equity_ai_model || default_model
    }
  end
end
