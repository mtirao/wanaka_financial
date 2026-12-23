defmodule PersonalFinancial.EquitiesDailySyncTest do
  use PersonalFinancial.DataCase, async: false

  alias PersonalFinancial.Equities.{DailySync, MarketData}
  alias PersonalFinancial.{Events, Holdings}
  alias PersonalFinancial.Workers.EquityValuationWorker

  describe "MarketData.parse_yahoo_latest_quote/2" do
    test "extracts latest adjclose, currency, and trading date from Yahoo chart JSON" do
      # 2026-12-18T21:00:00Z = 1797627600
      payload =
        Jason.encode!(%{
          "chart" => %{
            "result" => [
              %{
                "meta" => %{"currency" => "USD", "regularMarketPrice" => 340.0},
                "timestamp" => [1_797_541_200, 1_797_627_600],
                "indicators" => %{
                  "quote" => [%{"close" => [339.5, 342.01]}],
                  "adjclose" => [%{"adjclose" => [339.5, 342.01]}]
                }
              }
            ]
          }
        })

      {:ok, quote_map} = MarketData.parse_yahoo_latest_quote(payload, ~D[2026-12-20])
      assert quote_map.price == 342.01
      assert quote_map.currency == "USD"
      assert quote_map.as_of == ~D[2026-12-18]
    end

    test "normalizes GBp (London pence) to GBP by dividing by 100 and clamps future dates" do
      # 2026-12-25T10:00:00Z (future relative to today=2026-12-22)
      future_ts = DateTime.to_unix(~U[2026-12-25 10:00:00Z])

      payload =
        Jason.encode!(%{
          "chart" => %{
            "result" => [
              %{
                "meta" => %{"currency" => "GBp", "regularMarketPrice" => 8540.0, "regularMarketTime" => future_ts},
                "timestamp" => [],
                "indicators" => %{}
              }
            ]
          }
        })

      {:ok, quote_map} = MarketData.parse_yahoo_latest_quote(payload, ~D[2026-12-22])
      assert_in_delta quote_map.price, 85.40, 0.001
      assert quote_map.currency == "GBP"
      assert quote_map.as_of == ~D[2026-12-22]
    end
  end

  describe "DailySync.sync_all/1" do
    test "syncs equity holdings with quantity, deduplicates tickers, converts FX, skips lump-sum/non-tickers, and is idempotent" do
      {user1, _} = create_user_fixture()
      {user2, _} = create_user_fixture()
      Events.subscribe(user1.id)

      # 1. Eligible USD equity (user1)
      {:ok, aapl1} =
        Holdings.create_asset(user1.id, %{
          "kind" => "asset",
          "name" => "AAPL",
          "category" => "equity",
          "currency" => "USD",
          "quantity" => 10,
          "value" => 300.0,
          "valuedAt" => "2026-12-10"
        })

      # 2. Same ticker held in EUR by user2 (tests deduplication + FX conversion)
      {:ok, aapl2} =
        Holdings.create_asset(user2.id, %{
          "kind" => "asset",
          "name" => "aapl",
          "category" => "equity",
          "currency" => "EUR",
          "quantity" => 5,
          "value" => 280.0,
          "valuedAt" => "2026-12-10"
        })

      # 3. Equity WITHOUT quantity (lump sum) -> must be skipped
      {:ok, lump_sum} =
        Holdings.create_asset(user1.id, %{
          "kind" => "asset",
          "name" => "VOO",
          "category" => "equity",
          "currency" => "USD",
          "value" => 15_000.0,
          "valuedAt" => "2026-12-10"
        })

      # 4. Equity with invalid ticker name -> must be skipped cleanly
      {:ok, _non_ticker} =
        Holdings.create_asset(user1.id, %{
          "kind" => "asset",
          "name" => "Private Startup Shares",
          "category" => "equity",
          "currency" => "USD",
          "quantity" => 100,
          "value" => 25.0,
          "valuedAt" => "2026-12-10"
        })

      # 5. Equity with manual valuation already recorded on 2026-12-18 -> must NOT be overwritten
      {:ok, manual_msft} =
        Holdings.create_asset(user1.id, %{
          "kind" => "asset",
          "name" => "MSFT",
          "category" => "equity",
          "currency" => "USD",
          "quantity" => 4,
          "value" => 410.0,
          "valuedAt" => "2026-12-18"
        })

      # Flush PubSub messages from setup
      flush_inbox()

      calls_agent = start_supervised!({Agent, fn -> [] end})

      quote_fn = fn ticker ->
        Agent.update(calls_agent, &[ticker | &1])

        case ticker do
          "AAPL" -> {:ok, %{price: 342.0, currency: "USD", as_of: ~D[2026-12-18]}}
          "MSFT" -> {:ok, %{price: 425.5, currency: "USD", as_of: ~D[2026-12-18]}}
          _ -> {:error, :not_found, nil, "not found"}
        end
      end

      fx_fn = fn
        "EUR", "USD", _date -> {:ok, 0.90}
        _, _, _ -> :error
      end

      {:ok, summary1} =
        DailySync.sync_all(today: ~D[2026-12-20], quote_fn: quote_fn, fx_fn: fx_fn, max_concurrency: 1)

      # Only 2 unique valid tickers fetched (AAPL once even though 2 users hold it, plus MSFT)
      fetched_tickers = Agent.get(calls_agent, &Enum.sort/1)
      assert fetched_tickers == ["AAPL", "MSFT"]

      assert summary1.eligible == 4
      assert summary1.unique_tickers == 2
      assert summary1.updated == 2
      assert summary1.unchanged == 0
      # 1 invalid ticker + 1 manual valuation preserved
      assert summary1.skipped == 2
      assert summary1.failed == 0

      # PubSub broadcast fired for user1
      assert_received {:user_event, :holdings_changed}

      # Verify user1 AAPL valuation created with USD price
      {:ok, aapl1_vals} = Holdings.list_valuations(user1.id, aapl1.id)
      assert length(aapl1_vals) == 2
      assert hd(aapl1_vals).valuedAt == "2026-12-18"
      assert Jason.decode!(Jason.encode!(hd(aapl1_vals).value)) == 342.0
      assert hd(aapl1_vals).note == "Auto market close (AAPL)"

      # Verify user2 AAPL valuation created with EUR converted price (342.0 * 0.90 = 307.80)
      {:ok, aapl2_vals} = Holdings.list_valuations(user2.id, aapl2.id)
      assert length(aapl2_vals) == 2
      assert hd(aapl2_vals).valuedAt == "2026-12-18"
      assert Jason.decode!(Jason.encode!(hd(aapl2_vals).value)) == 307.8
      assert hd(aapl2_vals).note == "Auto market close (AAPL · 342.00 USD → EUR)"

      # Lump-sum VOO was untouched
      {:ok, voo_vals} = Holdings.list_valuations(user1.id, lump_sum.id)
      assert length(voo_vals) == 1
      assert Jason.decode!(Jason.encode!(hd(voo_vals).value)) == 15_000.0

      # Manual MSFT valuation on 2026-12-18 was untouched
      {:ok, msft_vals} = Holdings.list_valuations(user1.id, manual_msft.id)
      assert length(msft_vals) == 1
      assert Jason.decode!(Jason.encode!(hd(msft_vals).value)) == 410.0

      # Second run on same trading day (e.g. weekend) is idempotent -> unchanged!
      {:ok, summary2} =
        DailySync.sync_all(today: ~D[2026-12-20], quote_fn: quote_fn, fx_fn: fx_fn, max_concurrency: 1)

      assert summary2.updated == 0
      assert summary2.unchanged == 2
      assert summary2.skipped == 2
      assert summary2.failed == 0

      # If price revises on same day for an auto-created valuation, it updates in place (no duplicate row)
      revised_quote_fn = fn
        "AAPL" -> {:ok, %{price: 345.0, currency: "USD", as_of: ~D[2026-12-18]}}
        "MSFT" -> {:ok, %{price: 425.5, currency: "USD", as_of: ~D[2026-12-18]}}
      end

      {:ok, summary3} =
        DailySync.sync_all(today: ~D[2026-12-20], quote_fn: revised_quote_fn, fx_fn: fx_fn, max_concurrency: 1)

      assert summary3.updated == 2
      {:ok, aapl1_vals_after} = Holdings.list_valuations(user1.id, aapl1.id)
      assert length(aapl1_vals_after) == 2
      assert Jason.decode!(Jason.encode!(hd(aapl1_vals_after).value)) == 345.0
    end
  end

  describe "EquityValuationWorker" do
    test "perform/1 succeeds cleanly when there are no eligible equity holdings" do
      assert :ok = EquityValuationWorker.perform(%Oban.Job{})
    end

    test "last_scheduled_window/1 returns previous 22:30 UTC boundary" do
      assert EquityValuationWorker.last_scheduled_window(~U[2026-12-23 14:00:00Z]) == ~U[2026-12-22 22:30:00Z]
      assert EquityValuationWorker.last_scheduled_window(~U[2026-12-23 22:30:00Z]) == ~U[2026-12-23 22:30:00Z]
      assert EquityValuationWorker.last_scheduled_window(~U[2026-12-23 23:15:00Z]) == ~U[2026-12-23 22:30:00Z]
    end

    test "reboot trigger skips when a completed job already exists since last scheduled window" do
      now = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)

      PersonalFinancial.Repo.insert_all("oban_jobs", [
        %{
          queue: "equities",
          worker: "PersonalFinancial.Workers.EquityValuationWorker",
          args: %{},
          state: "completed",
          attempt: 1,
          max_attempts: 3,
          inserted_at: now,
          scheduled_at: now,
          attempted_at: now,
          completed_at: now
        }
      ])

      assert EquityValuationWorker.already_synced_since?(EquityValuationWorker.last_scheduled_window(DateTime.utc_now()))
      assert :ok = EquityValuationWorker.perform(%Oban.Job{args: %{"trigger" => "reboot"}})
    end
  end

  defp flush_inbox do
    receive do
      _ -> flush_inbox()
    after
      0 -> :ok
    end
  end
end
