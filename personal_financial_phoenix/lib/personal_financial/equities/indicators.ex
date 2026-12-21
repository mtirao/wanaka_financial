defmodule PersonalFinancial.Equities.Indicators do
  @moduledoc """
  Pure technical indicator calculations over chronological OHLCV bars,
  ported 1:1 from `EquityIndicators.hs`.
  """

  def default_config do
    %{
      rsi_window: 14,
      macd_fast: 12,
      macd_slow: 26,
      macd_signal: 9,
      bb_window: 20,
      bb_std: 2.0,
      sma_short: 50,
      sma_long: 200,
      volume_window: 20,
      volume_spike_multiplier: 1.5
    }
  end

  def compute(_cfg, _sym, []), do: nil

  def compute(cfg, sym, bars) when is_list(bars) do
    latest = List.last(bars)
    closes = Enum.map(bars, &(&1.close * 1.0))
    volumes = Enum.map(bars, &(&1.volume * 1.0))
    n_closes = length(closes)
    n_vols = length(volumes)

    rsi = compute_rsi(cfg.rsi_window, closes, n_closes)
    {macd_line, macd_signal, macd_hist} = compute_macd(cfg.macd_fast, cfg.macd_slow, cfg.macd_signal, closes, n_closes)
    {bb_upper, bb_middle, bb_lower, bb_pct_b} = compute_bollinger(cfg.bb_window, cfg.bb_std, closes, n_closes, latest.close * 1.0)
    sma50 = compute_sma(cfg.sma_short, closes, n_closes)
    sma200 = compute_sma(cfg.sma_long, closes, n_closes)
    vol_avg = compute_sma(cfg.volume_window, volumes, n_vols)
    vol_spike = not is_nil(vol_avg) and latest.volume * 1.0 > vol_avg * cfg.volume_spike_multiplier

    %{
      ticker: sym,
      close: latest.close * 1.0,
      volume: latest.volume * 1.0,
      rsi: rsi,
      macd_line: macd_line,
      macd_signal: macd_signal,
      macd_histogram: macd_hist,
      bb_upper: bb_upper,
      bb_middle: bb_middle,
      bb_lower: bb_lower,
      bb_pct_b: bb_pct_b,
      sma50: sma50,
      sma200: sma200,
      volume_avg_20d: vol_avg,
      volume_spike: vol_spike
    }
  end

  defp compute_rsi(window, _closes, n) when window <= 0 or n < window + 1, do: nil

  defp compute_rsi(window, closes, _n) do
    diffs = Enum.zip_with(tl(closes), closes, fn c2, c1 -> c2 - c1 end)
    ups = [0.0 | Enum.map(diffs, fn d -> if d > 0, do: d, else: 0.0 end)]
    downs = [0.0 | Enum.map(diffs, fn d -> if d < 0, do: -d, else: 0.0 end)]
    alpha = 1.0 / window

    ema_up = List.last(ewm(alpha, ups))
    ema_down = List.last(ewm(alpha, downs))

    cond do
      is_nil(ema_up) or is_nil(ema_down) -> nil
      ema_down == 0.0 and ema_up == 0.0 -> nil
      ema_down == 0.0 -> 100.0
      true -> 100.0 - 100.0 / (1.0 + ema_up / ema_down)
    end
  end

  defp compute_macd(fast, slow, sig, _closes, n)
       when fast <= 0 or slow <= 0 or sig <= 0 or n < slow + sig,
       do: {nil, nil, nil}

  defp compute_macd(fast, slow, sig, closes, _n) do
    ema_fast = ewm(span_alpha(fast), closes)
    ema_slow = ewm(span_alpha(slow), closes)
    macd_valid = Enum.zip_with(Enum.drop(ema_fast, slow - 1), Enum.drop(ema_slow, slow - 1), &(&1 - &2))
    sig_series = ewm(span_alpha(sig), macd_valid)

    case {List.last(macd_valid), List.last(sig_series)} do
      {ml, ms} when is_number(ml) and is_number(ms) -> {ml, ms, ml - ms}
      _ -> {nil, nil, nil}
    end
  end

  defp compute_bollinger(window, _std_dev, _closes, n, _latest) when window <= 0 or n < window,
    do: {nil, nil, nil, nil}

  defp compute_bollinger(window, std_dev, closes, n, latest_close) do
    ws = Enum.drop(closes, n - window)
    mavg = mean(ws)
    variance = ws |> Enum.map(fn x -> (x - mavg) * (x - mavg) end) |> mean()
    mstd = :math.sqrt(variance)
    upper = mavg + std_dev * mstd
    lower = mavg - std_dev * mstd
    width = upper - lower
    pct_b = if width == 0.0, do: nil, else: (latest_close - lower) / width
    {upper, mavg, lower, pct_b}
  end

  defp compute_sma(window, _xs, n) when window <= 0 or n < window, do: nil
  defp compute_sma(window, xs, n), do: xs |> Enum.drop(n - window) |> mean()

  defp span_alpha(span), do: 2.0 / (span + 1.0)

  defp ewm(_alpha, []), do: []

  defp ewm(alpha, [first | rest]) do
    {rev, _} =
      Enum.reduce(rest, {[first], first}, fn curr, {acc, prev} ->
        next = alpha * curr + (1.0 - alpha) * prev
        {[next | acc], next}
      end)

    Enum.reverse(rev)
  end

  defp mean([]), do: 0.0
  defp mean(xs), do: Enum.sum(xs) / length(xs)
end
