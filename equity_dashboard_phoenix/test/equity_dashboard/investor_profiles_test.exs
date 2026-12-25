defmodule EquityDashboard.InvestorProfilesTest do
  use EquityDashboard.DataCase, async: true

  alias EquityDashboard.InvestorProfiles

  test "assesses and persists shared investor_profiles with exact Wanaka scoring parity" do
    {user, _} = create_user_fixture()
    assert :missing = InvestorProfiles.check_standing(user.id)

    {:ok, profile} = InvestorProfiles.assess(user.id, valid_assessment_params())
    # horizon 20*4=60 + ef 6*6=36 => capacity 96; intermediate 25 + buy_more 60 => tolerance 85; min=85 => aggressive (90% equities)
    assert profile.capacity_score == 96
    assert profile.tolerance_score == 85
    assert profile.risk_score == 85
    assert profile.risk_tier == "aggressive"
    assert profile.equities_pct == 90
    assert {:current, _} = InvestorProfiles.check_standing(user.id)
  end
end
