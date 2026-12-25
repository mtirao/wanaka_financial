defmodule EquityDashboard.InvestorProfiles do
  @moduledoc """
  Reads and updates the shared `investor_profiles` table with exact scoring
  and annual review policy parity with Wanaka Personal Financial.
  """
  alias EquityDashboard.{Events, Repo, Validation}
  alias EquityDashboard.InvestorProfiles.{InvestorProfile, Policy, Scoring}

  @valid_experience ~w(beginner intermediate advanced)
  @valid_reactions ~w(sell_everything sell_some hold buy_more)

  def get_profile(user_id) when is_binary(user_id) do
    Repo.get(InvestorProfile, user_id)
  end

  def check_standing(user_id, now \\ DateTime.utc_now()) when is_binary(user_id) do
    case get_profile(user_id) do
      nil -> :missing
      %InvestorProfile{updated_at: updated_at} -> Policy.standing(now, updated_at)
    end
  end

  def ui_standing(user_id, now \\ DateTime.utc_now()) do
    case check_standing(user_id, now) do
      :missing ->
        %{status: :missing, due_at: nil}

      {:expired, due_at} ->
        %{status: :expired, due_at: due_at}

      {:current, due_at} ->
        days_left = DateTime.diff(due_at, now, :day)

        if days_left <= 30 do
          %{status: :due_soon, due_at: due_at, days_left: max(0, days_left)}
        else
          %{status: :current, due_at: due_at}
        end
    end
  end

  def assess(user_id, params) when is_binary(user_id) and is_map(params) do
    with {:ok, horizon} <- parse_int_range(params["time_horizon_years"], 1, 60, "Investment horizon"),
         {:ok, ef_months} <- parse_int_range(params["emergency_fund_months"], 0, 120, "Emergency fund months"),
         {:ok, inv_amt} <- parse_positive_decimal(params["investable_amount"], "Investable amount"),
         {:ok, monthly} <- parse_non_neg_decimal(params["monthly_contribution"], "Monthly contribution"),
         {:ok, currency} <- parse_currency(params["currency"]),
         {:ok, exp} <- parse_enum(params["experience_level"], @valid_experience, "Experience level"),
         {:ok, max_loss} <- parse_int_range(params["max_acceptable_loss_pct"], 0, 100, "Max acceptable loss"),
         {:ok, reaction} <- parse_enum(params["market_drop_reaction"], @valid_reactions, "Market drop reaction") do
      esg? = params["esg_preference"] in [true, "true", "on", "1"]

      result =
        Scoring.evaluate(
          %{time_horizon_years: horizon, emergency_fund_months: ef_months},
          %{experience_level: exp, market_drop_reaction: reaction}
        )

      alloc = result.target_allocation
      now = DateTime.utc_now()
      existing = get_profile(user_id)

      row = %InvestorProfile{
        user_id: user_id,
        time_horizon_years: horizon,
        emergency_fund_months: ef_months,
        investable_amount: Decimal.round(inv_amt, 2),
        monthly_contribution: Decimal.round(monthly, 2),
        currency: currency,
        experience_level: exp,
        max_acceptable_loss_pct: max_loss,
        market_drop_reaction: reaction,
        esg_preference: esg?,
        capacity_score: result.capacity_score,
        tolerance_score: result.tolerance_score,
        risk_score: result.risk_score,
        risk_tier: result.risk_tier,
        equities_pct: alloc.equities_pct,
        fixed_income_pct: alloc.fixed_income_pct,
        alternatives_pct: alloc.alternatives_pct,
        cash_pct: alloc.cash_pct,
        created_at: (existing && existing.created_at) || now,
        updated_at: now
      }

      saved =
        Repo.insert!(row,
          on_conflict: [
            set: [
              time_horizon_years: row.time_horizon_years,
              emergency_fund_months: row.emergency_fund_months,
              investable_amount: row.investable_amount,
              monthly_contribution: row.monthly_contribution,
              currency: row.currency,
              experience_level: row.experience_level,
              max_acceptable_loss_pct: row.max_acceptable_loss_pct,
              market_drop_reaction: row.market_drop_reaction,
              esg_preference: row.esg_preference,
              capacity_score: row.capacity_score,
              tolerance_score: row.tolerance_score,
              risk_score: row.risk_score,
              risk_tier: row.risk_tier,
              equities_pct: row.equities_pct,
              fixed_income_pct: row.fixed_income_pct,
              alternatives_pct: row.alternatives_pct,
              cash_pct: row.cash_pct,
              updated_at: now
            ]
          ],
          conflict_target: :user_id
        )

      Events.broadcast(user_id, :investor_profile_changed)
      {:ok, saved}
    end
  end

  defp parse_int_range(val, min_v, max_v, label) do
    parsed =
      cond do
        is_integer(val) -> {:ok, val}
        is_binary(val) ->
          case Integer.parse(String.trim(val)) do
            {n, ""} -> {:ok, n}
            _ -> :error
          end
        true -> :error
      end

    case parsed do
      {:ok, n} when n >= min_v and n <= max_v -> {:ok, n}
      _ -> {:error, "#{label} must be between #{min_v} and #{max_v}."}
    end
  end

  defp parse_positive_decimal(val, label) do
    case Validation.parse_decimal(val) do
      {:ok, d} ->
        if Decimal.compare(d, 0) == :gt, do: {:ok, d}, else: {:error, "#{label} must be greater than 0."}

      :error ->
        {:error, "#{label} must be a valid number."}
    end
  end

  defp parse_non_neg_decimal(val, label) do
    case Validation.parse_decimal(val) do
      {:ok, d} ->
        if Decimal.compare(d, 0) != :lt, do: {:ok, d}, else: {:error, "#{label} must be 0 or greater."}

      :error ->
        {:error, "#{label} must be a valid number."}
    end
  end

  defp parse_currency(val) when is_binary(val) do
    up = String.upcase(String.trim(val))
    if Validation.valid_currency?(up), do: {:ok, up}, else: {:error, "Currency must be a 3-letter ISO code."}
  end

  defp parse_currency(_), do: {:error, "Currency is required."}

  defp parse_enum(val, allowed, label) when is_binary(val) do
    if val in allowed, do: {:ok, val}, else: {:error, "#{label} is invalid."}
  end

  defp parse_enum(_, _, label), do: {:error, "#{label} is required."}
end
