defmodule EquityDashboard.MarketData do
  @moduledoc """
  Unified market data, company fundamentals, SEC EDGAR, news, and technical analysis
  facade used by both the LiveView charts/workbench and the agentic AI research tools.
  """

  import Ecto.Query

  alias EquityDashboard.{Events, Fx, InvestorProfiles, Repo}
  alias EquityDashboard.MarketData.{CompanyNews, SecEdgar, Technicals, YahooChart, YahooFundamentals}
  alias EquityDashboard.Portfolio.{Asset, Valuation}

  @daily_window_days %{
    "1mo" => 31,
    "3mo" => 92,
    "6mo" => 184,
    "1y" => 366
  }

  defdelegate valid_timeframes(), to: YahooChart
  defdelegate get_chart(ticker, timeframe \\ "1y", opts \\ []), to: YahooChart, as: :fetch_chart
  defdelegate get_quote(ticker, opts \\ []), to: YahooChart, as: :fetch_quote
  defdelegate search_tickers(query, opts \\ []), to: YahooChart
  defdelegate get_fundamentals(ticker, opts \\ []), to: YahooFundamentals, as: :fetch
  defdelegate get_sec_filings(ticker, opts \\ []), to: SecEdgar, as: :fetch
  defdelegate get_company_news(ticker, company_name \\ nil, opts \\ []), to: CompanyNews, as: :fetch

  @doc """
  Fetches OHLCV chart data and computes full technical analysis (`Technicals.analyze/2`).
  For daily display windows (`"1mo"`, `"3mo"`, `"6mo"`, `"1y"`), fetches 2 years of daily
  bars so SMA-200, SMA-50, RSI-14, and MACD are fully warmed up before trimming the
  returned `chart.bars` and `technicals.series` to the requested display window.
  """
  def get_technical_analysis(ticker, timeframe \\ "1y", opts \\ []) when is_binary(ticker) do
    tf = String.downcase(String.trim(timeframe))
    window_days = Map.get(@daily_window_days, tf)
    fetch_tf = if window_days, do: "2y_daily", else: tf

    with {:ok, chart} <- YahooChart.fetch_chart(ticker, fetch_tf, opts) do
      case Technicals.analyze(chart.ticker, chart.bars) do
        nil ->
          {:error, {:not_found, "Insufficient bars to compute technicals for #{chart.ticker}"}}

        analysis ->
          {display_bars, display_analysis} =
            if window_days && chart.bars != [] do
              latest_ts = List.last(chart.bars).timestamp
              min_ts = latest_ts - window_days * 86_400
              kept_bars = Enum.filter(chart.bars, &(&1.timestamp >= min_ts))
              trimmed_bars = if kept_bars == [], do: chart.bars, else: kept_bars
              trimmed_analysis = Technicals.trim_series(analysis, min_ts)
              {trimmed_bars, trimmed_analysis}
            else
              {chart.bars, Technicals.strip_series_timestamps(analysis)}
            end

          {:ok,
           %{
             chart: %{chart | timeframe: tf, bars: display_bars},
             technicals: display_analysis
           }}
      end
    end
  end

  @doc """
  Fetches a live quote for a single owned equity asset and appends a valuation
  row to the shared Wanaka `valuations` table. Respects the Investor Profile gate.
  """
  def sync_holding_quote(user_id, asset_id, opts \\ [])
      when is_binary(user_id) and is_binary(asset_id) do
    with :ok <- ensure_current_profile(user_id),
         %Asset{} = asset <-
           Repo.one(
             from a in Asset,
               where: a.id == ^asset_id and a.user_id == ^user_id and a.kind == "asset" and a.category == "equity"
           ) || {:error, {:not_found, "Equity asset not found"}},
         {:ok, quote_data} <- YahooChart.fetch_quote(asset.name, opts) do
      persist_quote_valuation(user_id, asset, quote_data)
    end
  end

  @doc """
  Refreshes live quotes for all owned equities of `user_id`, writing fresh rows
  into the shared `valuations` table. Returns `{:ok, %{updated: n, failed: [{ticker, reason}]}}`.
  """
  def sync_all_holdings(user_id, opts \\ []) when is_binary(user_id) do
    with :ok <- ensure_current_profile(user_id) do
      equities =
        Repo.all(
          from a in Asset,
            where: a.user_id == ^user_id and a.kind == "asset" and a.category == "equity",
            order_by: [asc: fragment("upper(?)", a.name)]
        )

      {updated, failed} =
        Enum.reduce(equities, {0, []}, fn asset, {ok_count, errs} ->
          case YahooChart.fetch_quote(asset.name, opts) do
            {:ok, quote_data} ->
              case persist_quote_valuation(user_id, asset, quote_data) do
                {:ok, _} -> {ok_count + 1, errs}
                {:error, reason} -> {ok_count, [{asset.name, inspect(reason)} | errs]}
              end

            {:error, {_kind, msg}} ->
              {ok_count, [{asset.name, msg} | errs]}

            {:error, reason} ->
              {ok_count, [{asset.name, inspect(reason)} | errs]}
          end
        end)

      if updated > 0 do
        Events.broadcast(user_id, :portfolio_updated)
      end

      {:ok, %{updated: updated, failed: Enum.reverse(failed)}}
    end
  end

  defp persist_quote_valuation(user_id, %Asset{} = asset, quote_data) do
    rates = Fx.latest_rates().rates

    native_price =
      if quote_data.currency && quote_data.currency != asset.currency do
        Fx.convert(quote_data.price, quote_data.currency, asset.currency, rates)
      else
        quote_data.price
      end

    price_dec =
      native_price
      |> Decimal.from_float()
      |> Decimal.round(2)

    today = quote_data.as_of || Date.utc_today()

    existing_today =
      Repo.one(
        from v in Valuation,
          where: v.asset_id == ^asset.id and v.valued_at == ^today,
          order_by: [desc: v.created_at],
          limit: 1
      )

    result =
      case existing_today do
        %Valuation{} = existing ->
          existing
          |> Ecto.Changeset.change(%{
            value: price_dec,
            note: "Live quote sync (#{quote_data.ticker})"
          })
          |> Repo.update()

        nil ->
          %Valuation{
            id: Ecto.UUID.generate(),
            asset_id: asset.id,
            valued_at: today,
            value: price_dec,
            note: "Live quote sync (#{quote_data.ticker})",
            created_at: DateTime.utc_now()
          }
          |> Repo.insert()
      end

    case result do
      {:ok, val} ->
        Events.broadcast(user_id, :portfolio_updated)
        {:ok, %{valuation: val, quote: quote_data}}

      err ->
        err
    end
  end

  defp ensure_current_profile(user_id) do
    case InvestorProfiles.check_standing(user_id) do
      {:current, _} ->
        :ok

      :missing ->
        {:error, {:investor_profile_required, "Complete your Investor Profile assessment before syncing holdings."}}

      {:expired, _} ->
        {:error, {:investor_profile_expired, "Your annual Investor Profile review is due. Please retake the assessment first."}}
    end
  end
end
