defmodule PersonalFinancial.Preferences do
  @moduledoc """
  Per-user preferences (`baseCurrency`, default `"USD"`).
  """
  alias PersonalFinancial.Preferences.Preference
  alias PersonalFinancial.{Events, Repo, Validation}

  @default_base_currency "USD"

  def default_dto, do: %{baseCurrency: @default_base_currency}

  def get_preferences(user_id) when is_binary(user_id) do
    case Repo.get(Preference, user_id) do
      %Preference{base_currency: curr} -> %{baseCurrency: curr}
      nil -> default_dto()
    end
  end

  def put_preferences(user_id, params) when is_map(params) do
    case Map.fetch(params, "baseCurrency") do
      {:ok, currency} when is_binary(currency) ->
        save_base_currency(user_id, currency)

      _ ->
        {:error, :bad_request, "key \"baseCurrency\" must be a string"}
    end
  end

  def put_preferences(_user_id, _), do: {:error, :bad_request, "expected a JSON object"}

  def patch_preferences(user_id, params) when is_map(params) do
    case Map.fetch(params, "baseCurrency") do
      :error ->
        {:ok, get_preferences(user_id)}

      {:ok, nil} ->
        {:ok, get_preferences(user_id)}

      {:ok, currency} when is_binary(currency) ->
        save_base_currency(user_id, currency)

      {:ok, _} ->
        {:error, :bad_request, "key \"baseCurrency\" must be a string"}
    end
  end

  def patch_preferences(_user_id, _), do: {:error, :bad_request, "expected a JSON object"}

  defp save_base_currency(user_id, currency) do
    with :ok <- Validation.run_checks([Validation.currency_code("baseCurrency", currency)]) do
      now = DateTime.utc_now()

      %Preference{
        user_id: user_id,
        base_currency: currency,
        updated_at: now
      }
      |> Repo.insert!(
        on_conflict: [set: [base_currency: currency, updated_at: now]],
        conflict_target: [:user_id]
      )

      Events.broadcast(user_id, :preferences_changed)
      {:ok, %{baseCurrency: currency}}
    end
  end
end
