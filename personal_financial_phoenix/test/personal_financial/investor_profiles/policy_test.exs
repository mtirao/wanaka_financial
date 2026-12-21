defmodule PersonalFinancial.InvestorProfiles.PolicyTest do
  use ExUnit.Case, async: true

  alias PersonalFinancial.InvestorProfiles.Policy

  test "review_due_at adds one calendar year and clips Feb 29 to Feb 28" do
    dt = ~U[2024-02-29 14:30:00Z]
    assert Policy.review_due_at(dt) == ~U[2025-02-28 14:30:00Z]

    normal = ~U[2025-06-15 09:00:00Z]
    assert Policy.review_due_at(normal) == ~U[2026-06-15 09:00:00Z]
  end

  test "standing returns :missing, {:current, due}, or {:expired, due}" do
    now = ~U[2026-06-15 09:00:00Z]
    assert Policy.standing(now, nil) == :missing

    recent = ~U[2025-06-16 09:00:00Z]
    assert Policy.standing(now, recent) == {:current, ~U[2026-06-16 09:00:00Z]}

    exact_due = ~U[2025-06-15 09:00:00Z]
    assert Policy.standing(now, exact_due) == {:expired, ~U[2026-06-15 09:00:00Z]}
  end
end
