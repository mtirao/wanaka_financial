defmodule EquityDashboard.PortfolioTest do
  use EquityDashboard.DataCase, async: true

  alias EquityDashboard.Portfolio
  alias EquityDashboard.Portfolio.{Asset, Valuation}

  test "enforces current investor profile before recording buy or sell trades" do
    {user, _} = create_user_fixture()

    assert {:error, :investor_profile_required, _} =
             Portfolio.record_buy(user.id, %{
               "ticker" => "AAPL",
               "quantity" => "5",
               "price" => "200",
               "currency" => "USD"
             })
  end

  test "record_buy and record_sell sync shared assets, valuations, cost basis, and realized/unrealized P&L" do
    {user, _} = create_user_fixture()
    assess_user!(user)

    # First buy: creates new equity asset + valuation + trade
    assert {:ok, %{asset: a1, valuation: v1, trade: t1}} =
             Portfolio.record_buy(user.id, %{
               "ticker" => "aapl",
               "quantity" => "10",
               "price" => "100.00",
               "fees" => "5.00",
               "currency" => "USD",
               "executed_at" => "2026-12-01",
               "thesis_note" => "Initial entry"
             })

    assert a1.name == "AAPL"
    assert a1.kind == "asset"
    assert a1.category == "equity"
    assert Decimal.equal?(a1.quantity, Decimal.new("10"))
    assert Decimal.equal?(v1.value, Decimal.new("100.00"))
    assert t1.side == "buy"

    # Second buy: increments existing asset quantity and records new valuation
    assert {:ok, %{asset: a2}} =
             Portfolio.record_buy(user.id, %{
               "ticker" => "AAPL",
               "quantity" => "10",
               "price" => "120.00",
               "currency" => "USD",
               "executed_at" => "2026-12-10"
             })

    assert a2.id == a1.id
    assert Decimal.equal?(a2.quantity, Decimal.new("20"))

    # Weighted average cost = (10*100 + 5 + 10*120) / 20 = 2205 / 20 = 110.25
    # Current price = 120.00 -> value = 2400.00, unrealized P&L = +195.00
    pos = Portfolio.get_position_by_ticker(user.id, "AAPL")
    assert pos.quantity == 20.0
    assert pos.avg_cost == 110.25
    assert pos.position_value == 2400.0
    assert pos.unrealized_pnl == 195.0

    # Partial sell: 5 shares @ 140 -> remaining 15 shares, realized P&L = 5*(140 - 110.25) = +148.75
    assert {:ok, %{asset: a3, closed: false}} =
             Portfolio.record_sell(user.id, %{
               "ticker" => "AAPL",
               "quantity" => "5",
               "price" => "140.00",
               "currency" => "USD",
               "executed_at" => "2026-12-15"
             })

    assert Decimal.equal?(a3.quantity, Decimal.new("15"))
    pos2 = Portfolio.get_position_by_ticker(user.id, "AAPL")
    assert pos2.realized_pnl == 148.75

    # Cannot sell more than held
    assert {:error, msg} =
             Portfolio.record_sell(user.id, %{
               "ticker" => "AAPL",
               "quantity" => "20",
               "price" => "140.00",
               "currency" => "USD"
             })

    assert msg =~ "only 15 held"

    # Full close removes asset row (Wanaka quantity > 0 constraint) while keeping trade journal
    assert {:ok, %{asset: nil, closed: true}} =
             Portfolio.record_sell(user.id, %{
               "ticker" => "AAPL",
               "quantity" => "15",
               "price" => "150.00",
               "currency" => "USD",
               "executed_at" => "2026-12-20"
             })

    assert Repo.get(Asset, a1.id) == nil
    assert length(Portfolio.list_trades(user.id, ticker: "AAPL")) == 4
  end

  test "portfolio_summary compares actual equity weight against Investor Profile target" do
    {user, _} = create_user_fixture()
    profile = assess_user!(user)
    assert profile.risk_tier == "aggressive"
    assert profile.equities_pct == 90

    # Seed a non-equity cash asset worth $5,000 + buy $5,000 of MSFT -> 50% actual vs 90% target (-40% gap)
    now = DateTime.utc_now()
    cash_id = Ecto.UUID.generate()

    Repo.insert!(%Asset{
      id: cash_id,
      user_id: user.id,
      kind: "asset",
      name: "Savings",
      category: "cash",
      currency: "USD",
      created_at: now,
      updated_at: now
    })

    Repo.insert!(%Valuation{
      id: Ecto.UUID.generate(),
      asset_id: cash_id,
      value: Decimal.new("5000.00"),
      valued_at: Date.utc_today(),
      created_at: now
    })

    assert {:ok, _} =
             Portfolio.record_buy(user.id, %{
               "ticker" => "MSFT",
               "quantity" => "10",
               "price" => "500.00",
               "currency" => "USD"
             })

    summary = Portfolio.portfolio_summary(user.id)
    assert summary.total_equity_base == 5000.0
    assert summary.total_assets_base == 10_000.0
    assert summary.actual_equity_pct == 50.0
    assert summary.target_equity_pct == 90
    assert summary.allocation_gap_pct == -40.0
  end
end
