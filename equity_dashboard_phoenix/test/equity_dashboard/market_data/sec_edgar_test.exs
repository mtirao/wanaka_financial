defmodule EquityDashboard.MarketData.SecEdgarTest do
  use ExUnit.Case, async: true

  alias EquityDashboard.MarketData.SecEdgar

  @tickers_json Jason.encode!(%{
                  "0" => %{"cik_str" => 320_193, "ticker" => "AAPL", "title" => "Apple Inc."},
                  "1" => %{"cik_str" => 1_067_983, "ticker" => "BRK-B", "title" => "BERKSHIRE HATHAWAY INC"}
                })

  @submissions_json Jason.encode!(%{
                      "name" => "Apple Inc.",
                      "filings" => %{
                        "recent" => %{
                          "form" => ["10-K", "4", "10-Q", "8-K"],
                          "filingDate" => ["2024-11-01", "2024-10-20", "2024-08-02", "2024-08-01"],
                          "reportDate" => ["2024-09-28", "2024-10-18", "2024-06-29", "2024-08-01"],
                          "accessionNumber" => ["0000320193-24-000123", "0000320193-24-000111", "0000320193-24-000081", "0000320193-24-000080"],
                          "primaryDocument" => ["aapl-20240928.htm", "form4.xml", "aapl-20240629.htm", "aapl-8k.htm"],
                          "primaryDocDescription" => ["10-K", "4", "10-Q", "8-K"]
                        }
                      }
                    })

  @facts_json Jason.encode!(%{
                "facts" => %{
                  "us-gaap" => %{
                    "RevenueFromContractWithCustomerExcludingAssessedTax" => %{
                      "units" => %{
                        "USD" => [
                          %{"form" => "10-K", "start" => "2022-09-25", "end" => "2023-09-30", "fy" => 2023, "fp" => "FY", "val" => 383_285_000_000, "filed" => "2023-11-03"},
                          %{"form" => "10-K", "start" => "2023-10-01", "end" => "2024-09-28", "fy" => 2024, "fp" => "FY", "val" => 391_035_000_000, "filed" => "2024-11-01"},
                          %{"form" => "10-Q", "start" => "2024-03-31", "end" => "2024-06-29", "fy" => 2024, "fp" => "Q3", "val" => 85_777_000_000, "filed" => "2024-08-02"}
                        ]
                      }
                    },
                    "NetIncomeLoss" => %{
                      "units" => %{
                        "USD" => [
                          %{"form" => "10-K", "start" => "2022-09-25", "end" => "2023-09-30", "fy" => 2023, "fp" => "FY", "val" => 96_995_000_000, "filed" => "2023-11-03"},
                          %{"form" => "10-K", "start" => "2023-10-01", "end" => "2024-09-28", "fy" => 2024, "fp" => "FY", "val" => 93_736_000_000, "filed" => "2024-11-01"}
                        ]
                      }
                    },
                    "EarningsPerShareDiluted" => %{
                      "units" => %{
                        "USD/shares" => [
                          %{"form" => "10-K", "start" => "2023-10-01", "end" => "2024-09-28", "fy" => 2024, "fp" => "FY", "val" => 6.08, "filed" => "2024-11-01"}
                        ]
                      }
                    }
                  }
                }
              })

  test "parse_company_tickers pads CIK to 10 digits" do
    {:ok, index} = SecEdgar.parse_company_tickers(@tickers_json)
    assert index["AAPL"] == %{cik: "0000320193", title: "Apple Inc."}
    assert index["BRK-B"].cik == "0001067983"
  end

  test "parse_submissions filters to target forms and builds valid EDGAR URLs" do
    {:ok, %{entity_name: name, filings: filings}} = SecEdgar.parse_submissions(@submissions_json, "0000320193")
    assert name == "Apple Inc."
    assert Enum.map(filings, & &1.form) == ["10-K", "10-Q", "8-K"]
    assert hd(filings).url == "https://www.sec.gov/Archives/edgar/data/320193/000032019324000123/aapl-20240928.htm"
  end

  test "parse_company_facts extracts sorted annual and quarterly GAAP metrics" do
    {:ok, %{annual: annual, quarterly: quarterly}} = SecEdgar.parse_company_facts(@facts_json)

    assert length(annual) == 2
    assert [y2023, y2024] = annual
    assert y2023.period == "2023"
    assert y2023.revenue == 383_285_000_000.0
    assert y2024.period == "2024"
    assert y2024.revenue == 391_035_000_000.0
    assert y2024.net_income == 93_736_000_000.0
    assert y2024.diluted_eps == 6.08

    assert [q3] = quarterly
    assert q3.period == "2024-06"
    assert q3.revenue == 85_777_000_000.0
  end

  test "fetch resolves US ticker end-to-end and returns available: false gracefully for non-US ticker" do
    plug = fn conn ->
      cond do
        String.ends_with?(conn.request_path, "/company_tickers.json") ->
          Plug.Conn.send_resp(conn, 200, @tickers_json)

        String.ends_with?(conn.request_path, "/CIK0000320193.json") and String.contains?(conn.request_path, "submissions") ->
          Plug.Conn.send_resp(conn, 200, @submissions_json)

        String.ends_with?(conn.request_path, "/CIK0000320193.json") and String.contains?(conn.request_path, "companyfacts") ->
          Plug.Conn.send_resp(conn, 200, @facts_json)

        true ->
          Plug.Conn.send_resp(conn, 404, "not found")
      end
    end

    {:ok, aapl} = SecEdgar.fetch("AAPL", req_options: [plug: plug])
    assert aapl.available == true
    assert aapl.cik == "0000320193"
    assert length(aapl.filings) == 3
    assert length(aapl.annual_financials) == 2

    {:ok, brk_cik} = SecEdgar.lookup_cik("BRK.B", plug: plug)
    assert brk_cik.cik == "0001067983"

    {:ok, san} = SecEdgar.fetch("SAN.MC", req_options: [plug: plug])
    assert san.available == false
    assert san.filings == []
  end
end
