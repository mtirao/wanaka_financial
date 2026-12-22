defmodule PersonalFinancial.Preferences do
  @moduledoc """
  Per-user preferences (`baseCurrency`, `equityAiProvider`, `equityAiModel`).
  """
  alias PersonalFinancial.Preferences.Preference
  alias PersonalFinancial.{Events, Repo, Validation}

  @default_base_currency "USD"
  @valid_ai_providers ~w(anthropic gemini antigravity)

  def valid_ai_providers, do: @valid_ai_providers

  def default_ai_provider do
    case Application.get_env(:personal_financial, :equity, []) |> Keyword.get(:ai_provider, :anthropic) do
      p when is_atom(p) ->
        s = Atom.to_string(p)
        if s in @valid_ai_providers, do: s, else: "anthropic"

      s when is_binary(s) ->
        norm = s |> String.trim() |> String.downcase()
        if norm in @valid_ai_providers, do: norm, else: "anthropic"

      _ ->
        "anthropic"
    end
  end

  def default_dto do
    %{
      baseCurrency: @default_base_currency,
      equityAiProvider: default_ai_provider(),
      equityAiModel: nil
    }
  end

  def get_preferences(user_id) when is_binary(user_id) do
    case Repo.get(Preference, user_id) do
      %Preference{} = pref -> to_dto(pref)
      nil -> default_dto()
    end
  end

  def put_preferences(user_id, params) when is_map(params) do
    existing = Repo.get(Preference, user_id)

    with {:ok, currency} <- require_currency(params),
         {:ok, provider} <- parse_optional_provider(params, existing && existing.equity_ai_provider),
         {:ok, model} <- parse_optional_model(params, existing && existing.equity_ai_model) do
      save_preferences(user_id, currency, provider, model)
    end
  end

  def put_preferences(_user_id, _), do: {:error, :bad_request, "expected a JSON object"}

  def patch_preferences(user_id, params) when is_map(params) do
    existing = Repo.get(Preference, user_id)
    current_currency = (existing && existing.base_currency) || @default_base_currency
    current_provider = existing && existing.equity_ai_provider
    current_model = existing && existing.equity_ai_model

    with {:ok, currency} <- parse_optional_currency(params, current_currency),
         {:ok, provider} <- parse_optional_provider(params, current_provider),
         {:ok, model} <- parse_optional_model(params, current_model) do
      if Map.has_key?(params, "baseCurrency") or
           Map.has_key?(params, "equityAiProvider") or
           Map.has_key?(params, "equityAiModel") do
        save_preferences(user_id, currency, provider, model)
      else
        {:ok, get_preferences(user_id)}
      end
    end
  end

  def patch_preferences(_user_id, _), do: {:error, :bad_request, "expected a JSON object"}

  defp to_dto(%Preference{} = pref) do
    %{
      baseCurrency: pref.base_currency || @default_base_currency,
      equityAiProvider: pref.equity_ai_provider || default_ai_provider(),
      equityAiModel: pref.equity_ai_model
    }
  end

  defp require_currency(params) do
    case Map.fetch(params, "baseCurrency") do
      {:ok, currency} when is_binary(currency) -> {:ok, currency}
      _ -> {:error, :bad_request, "key \"baseCurrency\" must be a string"}
    end
  end

  defp parse_optional_currency(params, fallback) do
    case Map.fetch(params, "baseCurrency") do
      :error -> {:ok, fallback}
      {:ok, nil} -> {:ok, fallback}
      {:ok, currency} when is_binary(currency) -> {:ok, currency}
      {:ok, _} -> {:error, :bad_request, "key \"baseCurrency\" must be a string"}
    end
  end

  defp parse_optional_provider(params, fallback) do
    case Map.fetch(params, "equityAiProvider") do
      :error -> {:ok, fallback}
      {:ok, nil} -> {:ok, nil}
      {:ok, ""} -> {:ok, nil}
      {:ok, val} when is_binary(val) -> {:ok, val |> String.trim() |> String.downcase()}
      {:ok, _} -> {:error, :bad_request, "key \"equityAiProvider\" must be a string or null"}
    end
  end

  defp parse_optional_model(params, fallback) do
    case Map.fetch(params, "equityAiModel") do
      :error ->
        {:ok, fallback}

      {:ok, nil} ->
        {:ok, nil}

      {:ok, val} when is_binary(val) ->
        trimmed = String.trim(val)
        {:ok, if(trimmed == "", do: nil, else: trimmed)}

      {:ok, _} ->
        {:error, :bad_request, "key \"equityAiModel\" must be a string or null"}
    end
  end

  defp save_preferences(user_id, currency, provider, model) do
    checks =
      [Validation.currency_code("baseCurrency", currency)] ++
        if(is_nil(provider), do: [], else: [Validation.one_of("equityAiProvider", @valid_ai_providers, provider)]) ++
        [Validation.optional_text("equityAiModel", 80, model)]

    with :ok <- Validation.run_checks(checks) do
      now = DateTime.utc_now()

      saved =
        %Preference{
          user_id: user_id,
          base_currency: currency,
          equity_ai_provider: provider,
          equity_ai_model: model,
          updated_at: now
        }
        |> Repo.insert!(
          on_conflict: [
            set: [
              base_currency: currency,
              equity_ai_provider: provider,
              equity_ai_model: model,
              updated_at: now
            ]
          ],
          conflict_target: [:user_id]
        )

      Events.broadcast(user_id, :preferences_changed)
      {:ok, to_dto(saved)}
    end
  end
end
