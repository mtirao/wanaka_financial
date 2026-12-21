defmodule PersonalFinancial.InvestorProfiles.Scoring do
  @moduledoc """
  Pure risk-scoring algorithm ported 1:1 from `InvestorScoring.hs`:

  - `capacity` (objective): `min(60, time_horizon_years * 4) + min(40, emergency_fund_months * 6)`
  - `tolerance` (subjective): experience (`10/25/40`) + market-drop reaction (`0/15/35/60`), capped at 100
  - `risk_score = min(capacity_score, tolerance_score)`
  - `risk_tier`: cut at 20 / 40 / 60 / 80 with fixed target allocations summing to 100.
  """

  @spec evaluate(map(), map()) :: map()
  def evaluate(capacity, tolerance) do
    c = score_capacity(capacity)
    t = score_tolerance(tolerance)
    score = min(c, t)
    tier = score_to_tier(score)

    %{
      capacity_score: c,
      tolerance_score: t,
      risk_score: score,
      risk_tier: tier,
      target_allocation: tier_to_allocation(tier)
    }
  end

  def score_capacity(%{time_horizon_years: years, emergency_fund_months: months}) do
    horizon_pts = min(60, years * 4)
    buffer_pts = min(40, months * 6)
    max(0, min(100, horizon_pts + buffer_pts))
  end

  def score_tolerance(%{experience_level: exp, market_drop_reaction: reaction}) do
    exp_pts =
      case exp do
        "beginner" -> 10
        "intermediate" -> 25
        "advanced" -> 40
      end

    reaction_pts =
      case reaction do
        "sell_everything" -> 0
        "sell_some" -> 15
        "hold" -> 35
        "buy_more" -> 60
      end

    min(100, exp_pts + reaction_pts)
  end

  def score_to_tier(score) when score < 20, do: "conservative"
  def score_to_tier(score) when score < 40, do: "moderate"
  def score_to_tier(score) when score < 60, do: "balanced"
  def score_to_tier(score) when score < 80, do: "growth"
  def score_to_tier(_score), do: "aggressive"

  def tier_to_allocation("conservative"), do: %{equities_pct: 20, fixed_income_pct: 55, alternatives_pct: 0, cash_pct: 25}
  def tier_to_allocation("moderate"), do: %{equities_pct: 40, fixed_income_pct: 45, alternatives_pct: 5, cash_pct: 10}
  def tier_to_allocation("balanced"), do: %{equities_pct: 60, fixed_income_pct: 30, alternatives_pct: 5, cash_pct: 5}
  def tier_to_allocation("growth"), do: %{equities_pct: 80, fixed_income_pct: 15, alternatives_pct: 5, cash_pct: 0}
  def tier_to_allocation("aggressive"), do: %{equities_pct: 90, fixed_income_pct: 0, alternatives_pct: 10, cash_pct: 0}
end
