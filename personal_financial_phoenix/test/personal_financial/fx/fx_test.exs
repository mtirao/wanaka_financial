defmodule PersonalFinancial.Fx.FxTest do
  use PersonalFinancial.DataCase, async: false

  alias PersonalFinancial.Fx.{Cache, Client, FxRateSnapshot, Math}
  alias PersonalFinancial.Workers.FxSnapshotWorker

  test "sanitize_per_usd_rates normalizes keys, drops invalid values, and guarantees USD=1.0" do
    raw = %{"eur" => 0.92, "  gbp " => 0.79, "BAD1" => 2.0, "NEG" => -5.0, "ZERO" => 0}
    cleaned = Math.sanitize_per_usd_rates(raw)

    assert cleaned == %{"USD" => 1.0, "EUR" => 0.92, "GBP" => 0.79}
    assert Math.sanitize_per_usd_rates(%{"bad" => -1}) == %{}
  end

  test "rebase_snapshot re-bases to known currency and returns empty rates for unknown base" do
    snap = %{as_of: ~D[2026-12-01], source: "test", per_usd_rates: %{"USD" => 1.0, "EUR" => 0.8, "GBP" => 0.6}}
    eur = Math.rebase_snapshot("EUR", snap)

    assert eur.base == "EUR"
    assert eur.rates["EUR"] == 1.0
    assert_in_delta eur.rates["USD"], 1.25, 0.0001
    assert_in_delta eur.rates["GBP"], 0.75, 0.0001

    unknown = Math.rebase_snapshot("ZZZ", snap)
    assert unknown.rates == %{}
  end

  test "build_fx_history and to_base_on pick closest on-or-before date with current-rate fallback" do
    s1 = %{as_of: ~D[2026-01-01], source: "db", per_usd_rates: %{"USD" => 1.0, "EUR" => 0.8}}
    s2 = %{as_of: ~D[2026-06-01], source: "db", per_usd_rates: %{"USD" => 1.0, "EUR" => 0.9, "ARS" => 1000.0}}
    cur = %{as_of: ~D[2026-12-01], source: "live", per_usd_rates: %{"USD" => 1.0, "EUR" => 1.0, "ARS" => 1200.0}}

    hist = Math.build_fx_history("USD", cur, [s1, s2])

    # Before first snapshot -> earliest (s1)
    assert_in_delta Math.to_base_on(hist, ~D[2025-12-15], "EUR"), 1.25, 0.0001
    # Between s1 and s2 -> s1 for EUR, fallback to current for ARS (missing in s1)
    assert_in_delta Math.to_base_on(hist, ~D[2026-03-10], "EUR"), 1.25, 0.0001
    assert_in_delta Math.to_base_on(hist, ~D[2026-03-10], "ARS"), 1.0 / 1200.0, 0.00001
    # After s2, before cur -> s2
    assert_in_delta Math.to_base_on(hist, ~D[2026-08-01], "EUR"), 1.0 / 0.9, 0.0001
    assert_in_delta Math.to_base_on(hist, ~D[2026-08-01], "ARS"), 1.0 / 1000.0, 0.00001
  end

  test "provider payload parsers handle ExchangeRate-API, Currency-API, Frankfurter, and custom" do
    today = ~D[2026-12-21]

    er_json = Jason.encode!(%{"result" => "success", "base_code" => "USD", "date" => "2026-12-20", "rates" => %{"EUR" => 0.92}})
    assert {:ok, %{as_of: ~D[2026-12-20], per_usd_rates: %{"USD" => 1.0, "EUR" => 0.92}}} =
             Client.parse_exchange_rate_api(today, er_json)

    ca_json = Jason.encode!(%{"date" => "2026-12-19", "usd" => %{"eur" => 0.91, "ars" => 1050}})
    assert {:ok, %{as_of: ~D[2026-12-19], per_usd_rates: %{"USD" => 1.0, "EUR" => 0.91, "ARS" => 1050.0}}} =
             Client.parse_currency_api(today, "Currency API", ca_json)

    ff_json = Jason.encode!(%{"base" => "USD", "date" => "2026-12-18", "rates" => %{"GBP" => 0.78}})
    assert {:ok, %{as_of: ~D[2026-12-18], per_usd_rates: %{"USD" => 1.0, "GBP" => 0.78}}} =
             Client.parse_frankfurter_api(today, ff_json)

    assert {:ok, %{as_of: ~D[2026-12-19]}} = Client.parse_any_fx_payload(today, "Custom", ca_json)
  end

  test "FxSnapshotWorker persists today's snapshot in fx_rate_snapshots" do
    assert :ok = FxSnapshotWorker.perform(%Oban.Job{args: %{}})
    row = Repo.get(FxRateSnapshot, Date.utc_today())
    assert row != nil
    assert row.rates["USD"] == 1.0
    Cache.clear_cache()
  end
end
