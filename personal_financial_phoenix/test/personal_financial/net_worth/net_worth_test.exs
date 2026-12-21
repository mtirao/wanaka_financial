defmodule PersonalFinancial.NetWorthTest do
  use ExUnit.Case, async: true

  alias PersonalFinancial.Expenses.Expense
  alias PersonalFinancial.Fx.Math
  alias PersonalFinancial.Holdings.{Asset, Valuation}
  alias PersonalFinancial.NetWorth

  test "aggregates assets, liabilities, equity quantity multiplier, expenses, historical FX, and missingRates" do
    t1 = ~U[2026-01-10 10:00:00Z]
    t2 = ~U[2026-06-10 10:00:00Z]

    a_bank = %Asset{id: "a1", kind: "asset", category: "bank_account", currency: "EUR", quantity: nil, created_at: t1}
    a_eq = %Asset{id: "a2", kind: "asset", category: "equity", currency: "USD", quantity: Decimal.new("10"), created_at: t1}
    a_debt = %Asset{id: "d1", kind: "liability", category: "credit_card", currency: "USD", quantity: nil, created_at: t1}
    a_missing = %Asset{id: "m1", kind: "asset", category: "other", currency: "ZZZ", quantity: nil, created_at: t1}

    vals = [
      %Valuation{id: "v1", asset_id: "a1", value: Decimal.new("1000"), valued_at: ~D[2026-01-10], created_at: t1},
      %Valuation{id: "v2", asset_id: "a1", value: Decimal.new("1000"), valued_at: ~D[2026-06-10], created_at: t2},
      # 10 shares * $50 = $500
      %Valuation{id: "v3", asset_id: "a2", value: Decimal.new("50"), valued_at: ~D[2026-06-10], created_at: t2},
      %Valuation{id: "v4", asset_id: "d1", value: Decimal.new("200"), valued_at: ~D[2026-06-10], created_at: t2}
    ]

    exps = [
      %Expense{id: "e1", date: ~D[2026-01-10], amount: Decimal.new("100"), currency: "EUR"},
      %Expense{id: "e2", date: ~D[2026-06-10], amount: Decimal.new("50"), currency: "ZZZ"}
    ]

    # Historical EUR rate: 0.8 EUR/USD on Jan 10 (1 EUR = $1.25), 1.0 EUR/USD on Jun 10 (1 EUR = $1.00)
    s_jan = %{as_of: ~D[2026-01-01], source: "db", per_usd_rates: %{"USD" => 1.0, "EUR" => 0.8}}
    s_jun = %{as_of: ~D[2026-06-01], source: "live", per_usd_rates: %{"USD" => 1.0, "EUR" => 1.0}}
    hist = Math.build_fx_history("USD", s_jun, [s_jan])

    summary = NetWorth.summarize_with_history("USD", hist, [a_bank, a_eq, a_debt, a_missing], vals, exps)

    assert summary.currency == "USD"
    assert summary.asOf == "2026-06-10"
    # Current totals: 1000 EUR @ 1.0 ($1000) + 10*50 USD ($500) = $1500 assets; $200 liabilities; 100 EUR @ Jan 1.25 ($125) expenses
    assert summary.totalAssets == 1500.0
    assert summary.totalLiabilities == 200.0
    assert summary.totalExpenses == 125.0
    assert summary.netWorth == 1175.0
    assert summary.assetCount == 2
    assert summary.liabilityCount == 1
    assert summary.expenseCount == 1
    assert summary.missingRates == ["ZZZ"]

    assert [p_jan, p_jun] = summary.history
    # Jan 10: 1000 EUR @ 1.25 = $1250 assets, 0 debt, 100 EUR @ 1.25 = $125 expenses -> $1125 netWorth
    assert p_jan == %{date: "2026-01-10", assets: 1250.0, liabilities: 0.0, expenses: 125.0, netWorth: 1125.0}
    assert p_jun == %{date: "2026-06-10", assets: 1500.0, liabilities: 200.0, expenses: 125.0, netWorth: 1175.0}
  end
end
