defmodule PersonalFinancial.Equities.Signals do
  @moduledoc """
  Composite BUY / HOLD / SELL voting engine ported 1:1 from `EquitySignals.hs`.
  """

  def default_config do
    %{
      rsi_oversold: 30.0,
      rsi_overbought: 70.0,
      buy_threshold: 2,
      sell_threshold: -2
    }
  end

  def signal_emoji("BUY"), do: "🟢"
  def signal_emoji("HOLD"), do: "🟡"
  def signal_emoji("SELL"), do: "🔴"

  def compute(cfg, ind) do
    {s1, r1} = vote_rsi(cfg, ind.rsi)
    {s2, r2} = vote_macd(ind.macd_histogram)
    {s3, r3} = vote_bollinger(ind.bb_pct_b)
    {s4, r4} = vote_moving_averages(ind.close, ind.sma50, ind.sma200)
    {s5, r5} = vote_volume_spike(ind)

    total_score = s1 + s2 + s3 + s4 + s5
    reasons = r1 ++ r2 ++ r3 ++ r4 ++ r5

    signal =
      cond do
        total_score >= cfg.buy_threshold -> "BUY"
        total_score <= cfg.sell_threshold -> "SELL"
        true -> "HOLD"
      end

    %{
      ticker: ind.ticker,
      signal: signal,
      score: total_score,
      emoji: signal_emoji(signal),
      reasons: reasons,
      indicators: ind
    }
  end

  def to_insight_dto(ev, ai_summary \\ nil, ai_note \\ nil) do
    ind = ev.indicators

    %{
      ticker: ev.ticker,
      signal: ev.signal,
      score: ev.score,
      emoji: ev.emoji,
      reasons: ev.reasons,
      aiSummary: ai_summary,
      aiNote: ai_note,
      indicators: %{
        close: ind.close,
        volume: ind.volume,
        rsi: ind.rsi,
        macdHistogram: ind.macd_histogram,
        macdLine: ind.macd_line,
        macdSignal: ind.macd_signal,
        bbUpper: ind.bb_upper,
        bbLower: ind.bb_lower,
        bbPctB: ind.bb_pct_b,
        sma50: ind.sma50,
        sma200: ind.sma200,
        volumeAvg20d: ind.volume_avg_20d,
        volumeSpike: ind.volume_spike
      }
    }
  end

  defp vote_rsi(_cfg, nil), do: {0, []}

  defp vote_rsi(cfg, r) do
    cond do
      r < cfg.rsi_oversold -> {1, ["RSI #{fmt(r, 1)} — oversold (< #{fmt_threshold(cfg.rsi_oversold)})"]}
      r > cfg.rsi_overbought -> {-1, ["RSI #{fmt(r, 1)} — overbought (> #{fmt_threshold(cfg.rsi_overbought)})"]}
      true -> {0, ["RSI #{fmt(r, 1)} — neutral"]}
    end
  end

  defp vote_macd(nil), do: {0, []}
  defp vote_macd(h) when h > 0, do: {1, ["MACD histogram +#{fmt(h, 4)} — bullish momentum"]}
  defp vote_macd(h) when h < 0, do: {-1, ["MACD histogram #{fmt(h, 4)} — bearish momentum"]}
  defp vote_macd(_), do: {0, ["MACD histogram 0 — neutral"]}

  defp vote_bollinger(nil), do: {0, []}
  defp vote_bollinger(pct_b) when pct_b < 0, do: {1, ["Price below lower Bollinger Band (%B=#{fmt(pct_b, 2)}) — oversold"]}
  defp vote_bollinger(pct_b) when pct_b > 1, do: {-1, ["Price above upper Bollinger Band (%B=#{fmt(pct_b, 2)}) — overbought"]}
  defp vote_bollinger(pct_b), do: {0, ["Price within Bollinger Bands (%B=#{fmt(pct_b, 2)})"]}

  defp vote_moving_averages(close_px, s50, s200) when is_number(s50) and is_number(s200) do
    cond do
      close_px > s50 and s50 > s200 ->
        {1, ["Golden zone: close #{fmt(close_px, 2)} > SMA50 #{fmt(s50, 2)} > SMA200 #{fmt(s200, 2)}"]}

      close_px < s50 and s50 < s200 ->
        {-1, ["Death zone: close #{fmt(close_px, 2)} < SMA50 #{fmt(s50, 2)} < SMA200 #{fmt(s200, 2)}"]}

      true ->
        {0, ["MA mixed: close #{fmt(close_px, 2)}, SMA50 #{fmt(s50, 2)}, SMA200 #{fmt(s200, 2)}"]}
    end
  end

  defp vote_moving_averages(close_px, s50, nil) when is_number(s50) do
    if close_px > s50 do
      {0, ["Close #{fmt(close_px, 2)} > SMA50 #{fmt(s50, 2)} (uptrend)"]}
    else
      {0, ["Close #{fmt(close_px, 2)} < SMA50 #{fmt(s50, 2)} (downtrend)"]}
    end
  end

  defp vote_moving_averages(_, _, _), do: {0, []}

  defp vote_volume_spike(%{volume_spike: false}), do: {0, []}

  defp vote_volume_spike(ind) do
    direction =
      cond do
        is_number(ind.macd_histogram) -> if(ind.macd_histogram > 0, do: 1, else: -1)
        is_number(ind.sma50) -> if(ind.close > ind.sma50, do: 1, else: -1)
        true -> 0
      end

    cond do
      direction > 0 -> {1, ["Volume spike confirming bullish move ↑"]}
      direction < 0 -> {-1, ["Volume spike confirming bearish move ↓"]}
      true -> {0, ["Volume spike — direction unclear"]}
    end
  end

  defp fmt(x, decimals), do: :erlang.float_to_binary(x * 1.0, decimals: decimals)

  defp fmt_threshold(x) do
    r = round(x)
    if r * 1.0 == x * 1.0, do: Integer.to_string(r), else: fmt(x, 1)
  end
end
