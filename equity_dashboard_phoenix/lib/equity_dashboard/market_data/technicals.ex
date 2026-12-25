defmodule EquityDashboard.MarketData.Technicals do
  @moduledoc """
  Pure functional technical analysis engine over chronological OHLCV bars.
  Computes full aligned time-series arrays ready for TradingView `lightweight-charts`
  (SMA 20/50/200, Bollinger Bands, Wilder RSI-14, MACD 12/26/9, ATR-14),
  automated swing support/resistance levels, and a composite rule-based score (-7..+7).
  """

  @doc """
  Computes full technical indicators, series, support/resistance levels, and
  composite signal from chronological OHLCV bars.
  """
  def analyze(ticker, bars) when is_binary(ticker) and is_list(bars) do
    case bars do
      [] ->
        nil

      _ ->
        latest_bar = List.last(bars)
        times = Enum.map(bars, & &1.time)
        timestamps = Enum.map(bars, & &1.timestamp)
        closes = Enum.map(bars, &(&1.close * 1.0))
        volumes = Enum.map(bars, &(&1.volume * 1.0))

        sma20_vals = rolling_sma(closes, 20)
        sma50_vals = rolling_sma(closes, 50)
        sma200_vals = rolling_sma(closes, 200)
        vol_sma20_vals = rolling_sma(volumes, 20)

        {bb_upper_vals, bb_mid_vals, bb_lower_vals, bb_pct_b_vals} =
          rolling_bollinger(closes, 20, 2.0)

        rsi14_vals = rsi_series(closes, 14)
        {macd_line_vals, macd_sig_vals, macd_hist_vals} = macd_series(closes, 12, 26, 9)
        atr14_vals = atr_series(bars, 14)

        latest_close = latest_bar.close * 1.0
        latest_vol = latest_bar.volume * 1.0
        latest_vol_sma20 = List.last(vol_sma20_vals)

        volume_spike =
          is_number(latest_vol_sma20) and latest_vol_sma20 > 0 and
            latest_vol > latest_vol_sma20 * 1.5

        latest_atr = List.last(atr14_vals)

        atr_pct =
          if is_number(latest_atr) and latest_close > 0,
            do: Float.round(latest_atr / latest_close * 100.0, 2),
            else: nil

        latest = %{
          close: round4(latest_close),
          volume: latest_vol,
          volume_avg_20d: maybe_round(latest_vol_sma20, 2),
          volume_spike: volume_spike,
          sma20: maybe_round(List.last(sma20_vals), 4),
          sma50: maybe_round(List.last(sma50_vals), 4),
          sma200: maybe_round(List.last(sma200_vals), 4),
          bb_upper: maybe_round(List.last(bb_upper_vals), 4),
          bb_middle: maybe_round(List.last(bb_mid_vals), 4),
          bb_lower: maybe_round(List.last(bb_lower_vals), 4),
          bb_pct_b: maybe_round(List.last(bb_pct_b_vals), 4),
          rsi14: maybe_round(List.last(rsi14_vals), 2),
          macd_line: maybe_round(List.last(macd_line_vals), 4),
          macd_signal: maybe_round(List.last(macd_sig_vals), 4),
          macd_histogram: maybe_round(List.last(macd_hist_vals), 4),
          atr14: maybe_round(latest_atr, 4),
          atr_pct: atr_pct
        }

        {support_levels, resistance_levels} = compute_support_resistance(bars, latest_close)
        {signal, score, reasons} = compute_composite_signal(latest, latest_bar)

        series = %{
          sma20: zip_series(times, timestamps, sma20_vals),
          sma50: zip_series(times, timestamps, sma50_vals),
          sma200: zip_series(times, timestamps, sma200_vals),
          bb_upper: zip_series(times, timestamps, bb_upper_vals),
          bb_middle: zip_series(times, timestamps, bb_mid_vals),
          bb_lower: zip_series(times, timestamps, bb_lower_vals),
          bb_pct_b: zip_series(times, timestamps, bb_pct_b_vals),
          rsi14: zip_series(times, timestamps, rsi14_vals, 2),
          macd_line: zip_series(times, timestamps, macd_line_vals),
          macd_signal: zip_series(times, timestamps, macd_sig_vals),
          macd_histogram: zip_series(times, timestamps, macd_hist_vals),
          atr14: zip_series(times, timestamps, atr14_vals)
        }

        %{
          ticker: String.upcase(ticker),
          bar_count: length(bars),
          signal: signal,
          score: score,
          reasons: reasons,
          latest: latest,
          support_levels: support_levels,
          resistance_levels: resistance_levels,
          series: series
        }
    end
  end

  @doc """
  Trims every time-series array in an `analyze/2` result to points with `timestamp >= min_ts`
  (preserving warm indicator values computed from earlier history) and strips internal timestamps
  so points match TradingView's `{time, value}` shape cleanly.
  """
  def trim_series(%{series: series} = analysis, min_ts) when is_integer(min_ts) do
    trimmed =
      Map.new(series, fn {k, points} ->
        kept =
          points
          |> Enum.filter(&(&1.timestamp >= min_ts))
          |> Enum.map(&%{time: &1.time, value: &1.value})

        {k, kept}
      end)

    %{analysis | series: trimmed}
  end

  def strip_series_timestamps(%{series: series} = analysis) do
    cleaned =
      Map.new(series, fn {k, points} ->
        {k, Enum.map(points, &%{time: &1.time, value: &1.value})}
      end)

    %{analysis | series: cleaned}
  end

  # ------------------------------------------------------------------ Rolling SMA

  defp rolling_sma(values, window) when window <= 0, do: List.duplicate(nil, length(values))

  defp rolling_sma(values, window) do
    {rev, _q, _sum, _count} =
      Enum.reduce(values, {[], :queue.new(), 0.0, 0}, fn v, {acc, q, sum, count} ->
        q2 = :queue.in(v, q)
        sum2 = sum + v
        count2 = count + 1

        if count2 > window do
          {{:value, oldest}, q3} = :queue.out(q2)
          sum3 = sum2 - oldest
          {[sum3 / window | acc], q3, sum3, window}
        else
          val = if count2 == window, do: sum2 / window, else: nil
          {[val | acc], q2, sum2, count2}
        end
      end)

    Enum.reverse(rev)
  end

  # ------------------------------------------------------------------ Bollinger Bands

  defp rolling_bollinger(closes, window, std_mult) do
    {rev_u, rev_m, rev_l, rev_b, _q, _count} =
      Enum.reduce(closes, {[], [], [], [], :queue.new(), 0}, fn c, {us, ms, ls, bs, q, count} ->
        q2 = :queue.in(c, q)
        count2 = count + 1

        {q3, count3} =
          if count2 > window do
            {_, popped} = :queue.out(q2)
            {popped, window}
          else
            {q2, count2}
          end

        if count3 == window do
          list = :queue.to_list(q3)
          mid = Enum.sum(list) / window
          var = Enum.reduce(list, 0.0, fn x, s -> s + (x - mid) * (x - mid) end) / window
          sd = :math.sqrt(var)
          up = mid + std_mult * sd
          lo = mid - std_mult * sd
          width = up - lo
          pct_b = if width == 0.0, do: nil, else: (c - lo) / width
          {[up | us], [mid | ms], [lo | ls], [pct_b | bs], q3, count3}
        else
          {[nil | us], [nil | ms], [nil | ls], [nil | bs], q3, count3}
        end
      end)

    {Enum.reverse(rev_u), Enum.reverse(rev_m), Enum.reverse(rev_l), Enum.reverse(rev_b)}
  end

  # ------------------------------------------------------------------ Wilder RSI(14)

  defp rsi_series(closes, window) when length(closes) <= window do
    List.duplicate(nil, length(closes))
  end

  defp rsi_series(closes, window) do
    diffs = Enum.zip_with(tl(closes), closes, fn c2, c1 -> c2 - c1 end)
    {first_diffs, rest_diffs} = Enum.split(diffs, window)

    init_gain =
      first_diffs
      |> Enum.map(&if(&1 > 0, do: &1, else: 0.0))
      |> Enum.sum()
      |> Kernel./(window)

    init_loss =
      first_diffs
      |> Enum.map(&if(&1 < 0, do: -&1, else: 0.0))
      |> Enum.sum()
      |> Kernel./(window)

    first_rsi = calc_rsi(init_gain, init_loss)

    {rev_tail, _, _} =
      Enum.reduce(rest_diffs, {[first_rsi], init_gain, init_loss}, fn d, {acc, avg_g, avg_l} ->
        gain = if d > 0, do: d, else: 0.0
        loss = if d < 0, do: -d, else: 0.0
        next_g = (avg_g * (window - 1) + gain) / window
        next_l = (avg_l * (window - 1) + loss) / window
        {[calc_rsi(next_g, next_l) | acc], next_g, next_l}
      end)

    List.duplicate(nil, window) ++ Enum.reverse(rev_tail)
  end

  defp calc_rsi(g, l) when g == 0.0 and l == 0.0, do: 50.0
  defp calc_rsi(_g, l) when l == 0.0, do: 100.0
  defp calc_rsi(g, l), do: 100.0 - 100.0 / (1.0 + g / l)

  # ------------------------------------------------------------------ MACD(12, 26, 9)

  defp macd_series(closes, fast, slow, signal_period) do
    n = length(closes)

    if n < slow + signal_period do
      nils = List.duplicate(nil, n)
      {nils, nils, nils}
    else
      ema_fast = ema_series(closes, fast)
      ema_slow = ema_series(closes, slow)

      macd_line_full =
        Enum.zip_with(ema_fast, ema_slow, fn f, s ->
          if is_number(f) and is_number(s), do: f - s, else: nil
        end)

      valid_macd = Enum.drop(macd_line_full, slow - 1)
      sig_valid = ema_series(valid_macd, signal_period)
      sig_full = List.duplicate(nil, slow - 1) ++ sig_valid

      hist_full =
        Enum.zip_with(macd_line_full, sig_full, fn m, s ->
          if is_number(m) and is_number(s), do: m - s, else: nil
        end)

      {macd_line_full, sig_full, hist_full}
    end
  end

  defp ema_series(values, period) when length(values) < period do
    List.duplicate(nil, length(values))
  end

  defp ema_series(values, period) do
    {init_slice, rest} = Enum.split(values, period)
    seed = Enum.sum(init_slice) / period
    alpha = 2.0 / (period + 1.0)

    {rev_tail, _} =
      Enum.reduce(rest, {[seed], seed}, fn v, {acc, prev} ->
        next = alpha * v + (1.0 - alpha) * prev
        {[next | acc], next}
      end)

    List.duplicate(nil, period - 1) ++ Enum.reverse(rev_tail)
  end

  # ------------------------------------------------------------------ ATR(14)

  defp atr_series(bars, window) when length(bars) <= window do
    List.duplicate(nil, length(bars))
  end

  defp atr_series([first | rest], window) do
    {rev_trs, _} =
      Enum.reduce(rest, {[first.high - first.low], first.close}, fn bar, {acc, prev_c} ->
        tr =
          Enum.max([
            bar.high - bar.low,
            abs(bar.high - prev_c),
            abs(bar.low - prev_c)
          ])

        {[tr | acc], bar.close}
      end)

    trs = Enum.reverse(rev_trs)
    {seed_trs, tail_trs} = Enum.split(trs, window)
    init_atr = Enum.sum(seed_trs) / window

    {rev_tail, _} =
      Enum.reduce(tail_trs, {[init_atr], init_atr}, fn tr, {acc, prev} ->
        next = (prev * (window - 1) + tr) / window
        {[next | acc], next}
      end)

    List.duplicate(nil, window - 1) ++ Enum.reverse(rev_tail)
  end

  # ------------------------------------------------------------------ Support & Resistance

  defp compute_support_resistance(bars, latest_close) do
    recent = Enum.take(bars, -180)
    n = length(recent)
    pivot_w = 5

    if n < pivot_w * 2 + 1 do
      {[], []}
    else
      tuple = List.to_tuple(recent)

      {sw_lows, sw_highs} =
        Enum.reduce(pivot_w..(n - pivot_w - 1), {[], []}, fn idx, {lows, highs} ->
          bar = elem(tuple, idx)
          neighbors = for j <- (idx - pivot_w)..(idx + pivot_w), j != idx, do: elem(tuple, j)

          is_low = Enum.all?(neighbors, fn nb -> bar.low <= nb.low end)
          is_high = Enum.all?(neighbors, fn nb -> bar.high >= nb.high end)

          {
            if(is_low, do: [bar.low | lows], else: lows),
            if(is_high, do: [bar.high | highs], else: highs)
          }
        end)

      supports =
        sw_lows
        |> Enum.filter(&(&1 < latest_close * 0.995))
        |> cluster_levels(0.015)
        |> Enum.sort(:desc)
        |> Enum.take(3)
        |> Enum.map(&Float.round(&1, 2))

      resistances =
        sw_highs
        |> Enum.filter(&(&1 > latest_close * 1.005))
        |> cluster_levels(0.015)
        |> Enum.sort(:asc)
        |> Enum.take(3)
        |> Enum.map(&Float.round(&1, 2))

      {supports, resistances}
    end
  end

  defp cluster_levels([], _tol), do: []

  defp cluster_levels(levels, tol) do
    levels
    |> Enum.sort()
    |> Enum.reduce([], fn lvl, clusters ->
      case clusters do
        [] ->
          [[lvl]]

        [current | rest] ->
          avg = Enum.sum(current) / length(current)

          if avg > 0 and abs(lvl - avg) / avg <= tol do
            [[lvl | current] | rest]
          else
            [[lvl], current | rest]
          end
      end
    end)
    |> Enum.map(fn cluster -> Enum.sum(cluster) / length(cluster) end)
  end

  # ------------------------------------------------------------------ Composite Score (-7..+7)

  defp compute_composite_signal(ind, latest_bar) do
    {s_rsi, r_rsi} = vote_rsi(ind.rsi14)
    {s_macd, r_macd} = vote_macd(ind.macd_histogram)
    {s_bb, r_bb} = vote_bollinger(ind.bb_pct_b)
    {s_ma, r_ma} = vote_moving_averages(ind.close, ind.sma20, ind.sma50, ind.sma200)
    {s_vol, r_vol} = vote_volume(ind, latest_bar)

    score = s_rsi + s_macd + s_bb + s_ma + s_vol
    reasons = r_rsi ++ r_macd ++ r_bb ++ r_ma ++ r_vol

    signal =
      cond do
        score >= 4 -> "STRONG_BUY"
        score >= 2 -> "BUY"
        score <= -4 -> "STRONG_SELL"
        score <= -2 -> "SELL"
        true -> "HOLD"
      end

    {signal, score, reasons}
  end

  defp vote_rsi(nil), do: {0, []}
  defp vote_rsi(r) when r < 25.0, do: {2, ["RSI(14) #{fmt(r, 1)} — deeply oversold (< 25)"]}
  defp vote_rsi(r) when r < 30.0, do: {1, ["RSI(14) #{fmt(r, 1)} — oversold (< 30)"]}
  defp vote_rsi(r) when r > 75.0, do: {-2, ["RSI(14) #{fmt(r, 1)} — heavily overbought (> 75)"]}
  defp vote_rsi(r) when r > 70.0, do: {-1, ["RSI(14) #{fmt(r, 1)} — overbought (> 70)"]}
  defp vote_rsi(r), do: {0, ["RSI(14) #{fmt(r, 1)} — neutral"]}

  defp vote_macd(nil), do: {0, []}
  defp vote_macd(h) when h > 0, do: {1, ["MACD histogram +#{fmt(h, 4)} — bullish momentum"]}
  defp vote_macd(h) when h < 0, do: {-1, ["MACD histogram #{fmt(h, 4)} — bearish momentum"]}
  defp vote_macd(_), do: {0, ["MACD histogram 0 — neutral"]}

  defp vote_bollinger(nil), do: {0, []}
  defp vote_bollinger(b) when b < 0, do: {1, ["Price below lower Bollinger Band (%B=#{fmt(b, 2)})"]}
  defp vote_bollinger(b) when b > 1, do: {-1, ["Price above upper Bollinger Band (%B=#{fmt(b, 2)})"]}
  defp vote_bollinger(b), do: {0, ["Price inside Bollinger Bands (%B=#{fmt(b, 2)})"]}

  defp vote_moving_averages(close, s20, s50, s200)
       when is_number(s50) and is_number(s200) do
    cond do
      close > s50 and s50 > s200 and is_number(s20) and close > s20 ->
        {2, ["Strong bullish trend: price > SMA20 > SMA50 > SMA200"]}

      close > s50 and s50 > s200 ->
        {1, ["Golden zone: price #{fmt(close, 2)} > SMA50 #{fmt(s50, 2)} > SMA200 #{fmt(s200, 2)}"]}

      close < s50 and s50 < s200 and is_number(s20) and close < s20 ->
        {-2, ["Strong bearish trend: price < SMA20 < SMA50 < SMA200"]}

      close < s50 and s50 < s200 ->
        {-1, ["Death zone: price #{fmt(close, 2)} < SMA50 #{fmt(s50, 2)} < SMA200 #{fmt(s200, 2)}"]}

      true ->
        {0, ["Moving averages mixed (SMA50 #{fmt(s50, 2)}, SMA200 #{fmt(s200, 2)})"]}
    end
  end

  defp vote_moving_averages(close, _s20, s50, nil) when is_number(s50) do
    if close > s50 do
      {1, ["Price #{fmt(close, 2)} above SMA50 #{fmt(s50, 2)}"]}
    else
      {-1, ["Price #{fmt(close, 2)} below SMA50 #{fmt(s50, 2)}"]}
    end
  end

  defp vote_moving_averages(_, _, _, _), do: {0, []}

  defp vote_volume(%{volume_spike: false}, _bar), do: {0, []}

  defp vote_volume(ind, bar) do
    bullish_day = bar.close >= bar.open

    cond do
      bullish_day and (is_nil(ind.macd_histogram) or ind.macd_histogram >= 0) ->
        {1, ["Volume spike (>1.5× 20d avg) confirming upside"]}

      not bullish_day and (is_nil(ind.macd_histogram) or ind.macd_histogram <= 0) ->
        {-1, ["Volume spike (>1.5× 20d avg) confirming downside"]}

      true ->
        {0, ["Elevated volume spike (>1.5× 20d avg)"]}
    end
  end

  # ------------------------------------------------------------------ Helpers

  defp zip_series(times, timestamps, vals, decimals \\ 4) do
    Enum.zip([times, timestamps, vals])
    |> Enum.flat_map(fn
      {t, ts, v} when is_number(v) ->
        [%{time: t, timestamp: ts, value: Float.round(v * 1.0, decimals)}]

      _ ->
        []
    end)
  end

  defp maybe_round(nil, _), do: nil
  defp maybe_round(x, d) when is_number(x), do: Float.round(x * 1.0, d)

  defp round4(x), do: Float.round(x * 1.0, 4)
  defp fmt(x, d), do: :erlang.float_to_binary(x * 1.0, decimals: d)
end
