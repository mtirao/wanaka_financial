defmodule EquityDashboard.MarketData.SecEdgar do
  @moduledoc """
  Official SEC EDGAR REST client (no API key required; sends compliant contact User-Agent).
  Resolves US tickers to 10-digit CIKs, fetches recent 10-K/10-Q/8-K/20-F/6-K filings,
  and extracts multi-year GAAP revenue, net income, operating cash flow, and diluted EPS
  from XBRL `companyfacts`. Gracefully returns `available: false` for non-US issuers.
  """

  alias EquityDashboard.MarketData.Cache

  @tickers_url "https://www.sec.gov/files/company_tickers.json"
  @submissions_base "https://data.sec.gov/submissions"
  @facts_base "https://data.sec.gov/api/xbrl/companyfacts"
  @tickers_ttl_ms 24 * 60 * 60_000
  @company_ttl_ms 6 * 60 * 60_000
  @target_forms MapSet.new(["10-K", "10-Q", "8-K", "20-F", "6-K"])

  @revenue_tags [
    "RevenueFromContractWithCustomerExcludingAssessedTax",
    "Revenues",
    "SalesRevenueNet",
    "RevenueFromContractWithCustomerIncludingAssessedTax",
    "InterestAndDividendIncomeOperating"
  ]
  @net_income_tags ["NetIncomeLoss", "ProfitLoss"]
  @ocf_tags ["NetCashProvidedByUsedInOperatingActivities"]
  @eps_tags ["EarningsPerShareDiluted", "EarningsPerShareBasic"]
  @equity_tags ["StockholdersEquity", "StockholdersEquityIncludingPortionAttributableToNoncontrollingInterest"]
  @debt_tags ["LongTermDebtNoncurrent", "LongTermDebt", "LongTermDebtAndCapitalLeaseObligations"]

  def user_agent do
    System.get_env("SEC_EDGAR_USER_AGENT") ||
      Application.get_env(:equity_dashboard, :sec_edgar_user_agent) ||
      "WanakaEquityIntelligence/1.0 (contact@wanaka.com.ar)"
  end

  @doc """
  Fetches SEC EDGAR filings and multi-year GAAP XBRL financials for `ticker`.
  Non-US tickers (e.g. `SAN.MC`, `YPFD.BA`) gracefully return `{:ok, %{available: false, ...}}`.
  """
  def fetch(ticker, opts \\ []) when is_binary(ticker) do
    clean_ticker = ticker |> String.trim() |> String.upcase()
    req_opts = Keyword.get(opts, :req_options, [])
    cache_key = {:sec_edgar, clean_ticker}

    fetcher = fn ->
      with {:ok, cik_entry} <- lookup_cik(clean_ticker, req_opts) do
        case cik_entry do
          nil ->
            {:ok, unavailable_payload(clean_ticker, "No SEC EDGAR filing found (non-US or unmapped issuer)")}

          %{cik: cik, title: title} ->
            filings_res = fetch_submissions(cik, req_opts)
            facts_res = fetch_company_facts(cik, req_opts)

            filings =
              case filings_res do
                {:ok, %{filings: f}} -> f
                _ -> []
              end

            entity_name =
              case filings_res do
                {:ok, %{entity_name: name}} when is_binary(name) and name != "" -> name
                _ -> title
              end

            {annual, quarterly} =
              case facts_res do
                {:ok, %{annual: a, quarterly: q}} -> {a, q}
                _ -> {[], []}
              end

            {:ok,
             %{
               available: true,
               ticker: clean_ticker,
               cik: cik,
               entity_name: entity_name,
               filings: filings,
               annual_financials: annual,
               quarterly_financials: quarterly
             }}
        end
      end
    end

    if req_opts != [] do
      fetcher.()
    else
      Cache.fetch(cache_key, @company_ttl_ms, fetcher, opts)
    end
  end

  @doc """
  Resolves a ticker symbol (e.g. `"AAPL"` or `"BRK.B"`) to `%{cik: "0000320193", title: ...}`
  or `nil` if not listed in SEC's `company_tickers.json`.
  """
  def lookup_cik(ticker, req_opts \\ []) when is_binary(ticker) do
    clean = ticker |> String.trim() |> String.upcase()

    fetcher = fn ->
      case Req.get(
             [
               url: @tickers_url,
               headers: [{"user-agent", user_agent()}, {"accept", "application/json"}],
               receive_timeout: 12_000,
               decode_body: false,
               retry: false
             ] ++ req_opts
           ) do
        {:ok, %{status: 200, body: body}} when is_binary(body) ->
          parse_company_tickers(body)

        {:ok, %{status: status}} ->
          {:error, {:unavailable, "SEC ticker index HTTP #{status}"}}

        {:error, _} ->
          {:error, {:unavailable, "SEC ticker index network error"}}
      end
    end

    index_res =
      if req_opts != [] do
        fetcher.()
      else
        Cache.fetch(:sec_company_tickers_map, @tickers_ttl_ms, fetcher)
      end

    case index_res do
      {:ok, map} ->
        dash_variant = String.replace(clean, ".", "-")
        {:ok, Map.get(map, clean) || Map.get(map, dash_variant)}

      {:error, _} = err ->
        err
    end
  end

  defp fetch_submissions(cik, req_opts) do
    url = "#{@submissions_base}/CIK#{cik}.json"

    case Req.get(
           [
             url: url,
             headers: [{"user-agent", user_agent()}, {"accept", "application/json"}],
             receive_timeout: 12_000,
             decode_body: false,
             retry: false
           ] ++ req_opts
         ) do
      {:ok, %{status: 200, body: body}} when is_binary(body) ->
        parse_submissions(body, cik)

      {:ok, %{status: status}} ->
        {:error, {:unavailable, "SEC submissions HTTP #{status}"}}

      {:error, _} ->
        {:error, {:unavailable, "SEC submissions network error"}}
    end
  end

  defp fetch_company_facts(cik, req_opts) do
    url = "#{@facts_base}/CIK#{cik}.json"

    case Req.get(
           [
             url: url,
             headers: [{"user-agent", user_agent()}, {"accept", "application/json"}],
             receive_timeout: 15_000,
             decode_body: false,
             retry: false
           ] ++ req_opts
         ) do
      {:ok, %{status: 200, body: body}} when is_binary(body) ->
        parse_company_facts(body)

      {:ok, %{status: status}} ->
        {:error, {:unavailable, "SEC companyfacts HTTP #{status}"}}

      {:error, _} ->
        {:error, {:unavailable, "SEC companyfacts network error"}}
    end
  end

  # ------------------------------------------------------------------ Pure Parsers

  @doc """
  Parses SEC `company_tickers.json` into `%{"AAPL" => %{cik: "0000320193", title: "Apple Inc."}}`.
  """
  def parse_company_tickers(raw) when is_binary(raw) do
    case Jason.decode(raw) do
      {:ok, map} when is_map(map) ->
        index =
          Enum.reduce(map, %{}, fn {_k, entry}, acc ->
            ticker = entry["ticker"]
            cik_raw = entry["cik_str"]

            if is_binary(ticker) and not is_nil(cik_raw) do
              cik = cik_raw |> to_string() |> String.pad_leading(10, "0")
              Map.put(acc, String.upcase(ticker), %{cik: cik, title: entry["title"]})
            else
              acc
            end
          end)

        {:ok, index}

      _ ->
        {:error, :invalid_payload}
    end
  end

  @doc """
  Parses SEC `submissions/CIK{cik}.json` to extract recent 10-K, 10-Q, 8-K, 20-F, and 6-K filings.
  """
  def parse_submissions(raw, cik) when is_binary(raw) do
    with {:ok, data} when is_map(data) <- Jason.decode(raw) do
      entity_name = Map.get(data, "name")
      recent = get_in(data, ["filings", "recent"]) || %{}
      forms = Map.get(recent, "form") || []
      filing_dates = Map.get(recent, "filingDate") || []
      report_dates = Map.get(recent, "reportDate") || []
      accessions = Map.get(recent, "accessionNumber") || []
      primary_docs = Map.get(recent, "primaryDocument") || []
      descriptions = Map.get(recent, "primaryDocDescription") || []

      cik_int = cik |> String.trim_leading("0") |> then(&if(&1 == "", do: "0", else: &1))

      filings =
        forms
        |> Enum.with_index()
        |> Enum.filter(fn {form, _idx} -> MapSet.member?(@target_forms, form) end)
        |> Enum.take(12)
        |> Enum.map(fn {form, idx} ->
          acc = Enum.at(accessions, idx) || ""
          acc_nodash = String.replace(acc, "-", "")
          doc = Enum.at(primary_docs, idx) || ""

          url =
            if acc_nodash != "" and doc != "" do
              "https://www.sec.gov/Archives/edgar/data/#{cik_int}/#{acc_nodash}/#{doc}"
            else
              "https://www.sec.gov/cgi-bin/browse-edgar?action=getcompany&CIK=#{cik}&type=#{URI.encode_www_form(form)}"
            end

          %{
            form: form,
            filing_date: Enum.at(filing_dates, idx),
            report_date: Enum.at(report_dates, idx),
            accession_number: acc,
            description: Enum.at(descriptions, idx) || form,
            url: url
          }
        end)

      {:ok, %{entity_name: entity_name, filings: filings}}
    else
      _ -> {:error, :invalid_payload}
    end
  end

  @doc """
  Parses SEC XBRL `companyfacts` JSON into sorted annual (up to 5 years) and
  quarterly (up to 8 quarters) GAAP financial statements.
  """
  def parse_company_facts(raw) when is_binary(raw) do
    with {:ok, %{"facts" => facts}} when is_map(facts) <- Jason.decode(raw) do
      us_gaap = Map.get(facts, "us-gaap") || Map.get(facts, "ifrs-full") || %{}

      annual_rev = extract_series(us_gaap, @revenue_tags, :annual, :flow)
      annual_ni = extract_series(us_gaap, @net_income_tags, :annual, :flow)
      annual_ocf = extract_series(us_gaap, @ocf_tags, :annual, :flow)
      annual_eps = extract_series(us_gaap, @eps_tags, :annual, :flow)
      annual_eq = extract_series(us_gaap, @equity_tags, :annual, :instant)
      annual_debt = extract_series(us_gaap, @debt_tags, :annual, :instant)

      annual =
        merge_periods(
          %{
            revenue: annual_rev,
            net_income: annual_ni,
            operating_cash_flow: annual_ocf,
            diluted_eps: annual_eps,
            stockholders_equity: annual_eq,
            long_term_debt: annual_debt
          },
          5
        )

      q_rev = extract_series(us_gaap, @revenue_tags, :quarterly, :flow)
      q_ni = extract_series(us_gaap, @net_income_tags, :quarterly, :flow)
      q_ocf = extract_series(us_gaap, @ocf_tags, :quarterly, :flow)
      q_eps = extract_series(us_gaap, @eps_tags, :quarterly, :flow)

      quarterly =
        merge_periods(
          %{
            revenue: q_rev,
            net_income: q_ni,
            operating_cash_flow: q_ocf,
            diluted_eps: q_eps
          },
          8
        )

      {:ok, %{annual: annual, quarterly: quarterly}}
    else
      _ -> {:error, :invalid_payload}
    end
  end

  defp extract_series(namespace, tags, cadence, metric_kind) do
    items =
      Enum.find_value(tags, [], fn tag ->
        case get_in(namespace, [tag, "units"]) do
          units when is_map(units) ->
            pick_unit_entries(units)
            |> case do
              [] -> nil
              list -> list
            end

          _ ->
            nil
        end
      end)

    items
    |> Enum.filter(&matching_entry?(&1, cadence, metric_kind))
    |> Enum.sort_by(fn e -> {e["end"] || "", e["filed"] || ""} end)
    |> Enum.reduce(%{}, fn entry, acc ->
      period_key = period_key(entry, cadence)

      if period_key do
        Map.put(acc, period_key, %{
          end_date: entry["end"],
          fy: entry["fy"],
          fp: entry["fp"],
          val: entry["val"] * 1.0
        })
      else
        acc
      end
    end)
  end

  defp pick_unit_entries(units) do
    Map.get(units, "USD") ||
      Map.get(units, "USD/shares") ||
      (units |> Map.values() |> List.first() || [])
  end

  defp matching_entry?(entry, cadence, metric_kind) do
    form = entry["form"]
    val = entry["val"]
    end_date = entry["end"]

    valid_form =
      case cadence do
        :annual -> form in ["10-K", "20-F"]
        :quarterly -> form in ["10-Q"]
      end

    valid_duration =
      case {metric_kind, entry["start"], end_date} do
        {:instant, _, d} when is_binary(d) ->
          true

        {:flow, s, e} when is_binary(s) and is_binary(e) ->
          with {:ok, ds} <- Date.from_iso8601(s),
               {:ok, de} <- Date.from_iso8601(e) do
            days = Date.diff(de, ds)

            case cadence do
              :annual -> days >= 300 and days <= 400
              :quarterly -> days >= 65 and days <= 115
            end
          else
            _ -> false
          end

        _ ->
          false
      end

    valid_form and valid_duration and is_number(val) and is_binary(end_date)
  end

  defp period_key(%{"end" => end_date}, :annual) when is_binary(end_date) do
    String.slice(end_date, 0, 4)
  end

  defp period_key(%{"end" => end_date}, :quarterly) when is_binary(end_date) do
    String.slice(end_date, 0, 7)
  end

  defp period_key(_, _), do: nil

  defp merge_periods(series_by_metric, limit) do
    all_keys =
      series_by_metric
      |> Map.values()
      |> Enum.flat_map(&Map.keys/1)
      |> Enum.uniq()
      |> Enum.sort(:desc)
      |> Enum.take(limit)
      |> Enum.reverse()

    Enum.map(all_keys, fn key ->
      base = %{period: key}

      Enum.reduce(series_by_metric, base, fn {metric, map}, acc ->
        case Map.get(map, key) do
          %{val: val, end_date: ed} ->
            acc
            |> Map.put(metric, val)
            |> Map.put_new(:end_date, ed)

          _ ->
            Map.put(acc, metric, nil)
        end
      end)
    end)
  end

  defp unavailable_payload(ticker, reason) do
    %{
      available: false,
      ticker: ticker,
      reason: reason,
      cik: nil,
      entity_name: nil,
      filings: [],
      annual_financials: [],
      quarterly_financials: []
    }
  end
end
