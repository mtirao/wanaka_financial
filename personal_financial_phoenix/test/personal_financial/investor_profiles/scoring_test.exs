defmodule PersonalFinancial.InvestorProfiles.ScoringTest do
  use ExUnit.Case, async: true

  alias PersonalFinancial.InvestorProfiles.Scoring

  test "capacity caps horizon at 60 and emergency fund at 40" do
    assert Scoring.score_capacity(%{time_horizon_years: 1, emergency_fund_months: 0}) == 4
    assert Scoring.score_capacity(%{time_horizon_years: 15, emergency_fund_months: 6}) == 96
    assert Scoring.score_capacity(%{time_horizon_years: 30, emergency_fund_months: 12}) == 100
  end

  test "tolerance sums experience and market-drop reaction capped at 100" do
    assert Scoring.score_tolerance(%{experience_level: "beginner", market_drop_reaction: "sell_everything"}) == 10
    assert Scoring.score_tolerance(%{experience_level: "intermediate", market_drop_reaction: "hold"}) == 60
    assert Scoring.score_tolerance(%{experience_level: "advanced", market_drop_reaction: "buy_more"}) == 100
  end

  test "risk score is min(capacity, tolerance) and maps to tiers and allocations summing to 100" do
    ev =
      Scoring.evaluate(
        %{time_horizon_years: 15, emergency_fund_months: 6},
        %{experience_level: "intermediate", market_drop_reaction: "hold"}
      )

    assert ev.capacity_score == 96
    assert ev.tolerance_score == 60
    assert ev.risk_score == 60
    assert ev.risk_tier == "growth"
    assert ev.target_allocation == %{equities_pct: 80, fixed_income_pct: 15, alternatives_pct: 5, cash_pct: 0}

    for score <- [0, 19, 20, 39, 40, 59, 60, 79, 80, 100] do
      tier = Scoring.score_to_tier(score)
      alloc = Scoring.tier_to_allocation(tier)
      assert alloc.equities_pct + alloc.fixed_income_pct + alloc.alternatives_pct + alloc.cash_pct == 100
    end
  end
end
