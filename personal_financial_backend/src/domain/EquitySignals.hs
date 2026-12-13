-- | Composite BUY / HOLD / SELL voting engine over computed technical indicators.
-- Port of @equity-insights/src/equity_insights/signals.py@.
module EquitySignals
  ( EquitySignal (..),
    signalToText,
    signalFromText,
    signalEmoji,
    SignalConfig (..),
    defaultSignalConfig,
    SignalEvaluation (..),
    computeSignal,
  )
where

import Data.Text (Text)
import qualified Data.Text as T
import Numeric (showFFloat)

import EquityIndicators (IndicatorSnapshot (..))

data EquitySignal = SignalBuy | SignalHold | SignalSell
  deriving stock (Eq, Ord, Show)

signalToText :: EquitySignal -> Text
signalToText SignalBuy = "BUY"
signalToText SignalHold = "HOLD"
signalToText SignalSell = "SELL"

signalFromText :: Text -> Maybe EquitySignal
signalFromText "BUY" = Just SignalBuy
signalFromText "HOLD" = Just SignalHold
signalFromText "SELL" = Just SignalSell
signalFromText _ = Nothing

signalEmoji :: EquitySignal -> Text
signalEmoji SignalBuy = "\x1F7E2" -- green circle
signalEmoji SignalHold = "\x1F7E1" -- yellow circle
signalEmoji SignalSell = "\x1F534" -- red circle

data SignalConfig = SignalConfig
  { rsiOversold :: Double,
    rsiOverbought :: Double,
    buyThreshold :: Int,
    sellThreshold :: Int
  }
  deriving stock (Eq, Show)

defaultSignalConfig :: SignalConfig
defaultSignalConfig =
  SignalConfig
    { rsiOversold = 30.0,
      rsiOverbought = 70.0,
      buyThreshold = 2,
      sellThreshold = -2
    }

data SignalEvaluation = SignalEvaluation
  { ticker :: Text,
    signal :: EquitySignal,
    score :: Int,
    emoji :: Text,
    reasons :: [Text],
    indicators :: IndicatorSnapshot
  }
  deriving stock (Eq, Show)

-- | Translate indicator values into a composite BUY / HOLD / SELL signal and human-readable reasons.
computeSignal :: SignalConfig -> IndicatorSnapshot -> SignalEvaluation
computeSignal cfg ind =
  let (s1, r1) = voteRsi cfg ind.rsi
      (s2, r2) = voteMacd ind.macdHistogram
      (s3, r3) = voteBollinger ind.bbPctB
      (s4, r4) = voteMovingAverages ind.close ind.sma50 ind.sma200
      (s5, r5) = voteVolumeSpike ind
      totalScore = s1 + s2 + s3 + s4 + s5
      allReasons = concat [r1, r2, r3, r4, r5]
      sig
        | totalScore >= cfg.buyThreshold = SignalBuy
        | totalScore <= cfg.sellThreshold = SignalSell
        | otherwise = SignalHold
   in SignalEvaluation
        { ticker = ind.ticker,
          signal = sig,
          score = totalScore,
          emoji = signalEmoji sig,
          reasons = allReasons,
          indicators = ind
        }

voteRsi :: SignalConfig -> Maybe Double -> (Int, [Text])
voteRsi _ Nothing = (0, [])
voteRsi cfg (Just r)
  | r < cfg.rsiOversold =
      (1, ["RSI " <> fmt1 r <> " \x2014 oversold (< " <> fmtThreshold cfg.rsiOversold <> ")"])
  | r > cfg.rsiOverbought =
      (-1, ["RSI " <> fmt1 r <> " \x2014 overbought (> " <> fmtThreshold cfg.rsiOverbought <> ")"])
  | otherwise =
      (0, ["RSI " <> fmt1 r <> " \x2014 neutral"])

voteMacd :: Maybe Double -> (Int, [Text])
voteMacd Nothing = (0, [])
voteMacd (Just h)
  | h > 0 = (1, ["MACD histogram +" <> fmt4 h <> " \x2014 bullish momentum"])
  | h < 0 = (-1, ["MACD histogram " <> fmt4 h <> " \x2014 bearish momentum"])
  | otherwise = (0, ["MACD histogram 0 \x2014 neutral"])

voteBollinger :: Maybe Double -> (Int, [Text])
voteBollinger Nothing = (0, [])
voteBollinger (Just pctB)
  | pctB < 0 = (1, ["Price below lower Bollinger Band (%B=" <> fmt2 pctB <> ") \x2014 oversold"])
  | pctB > 1 = (-1, ["Price above upper Bollinger Band (%B=" <> fmt2 pctB <> ") \x2014 overbought"])
  | otherwise = (0, ["Price within Bollinger Bands (%B=" <> fmt2 pctB <> ")"])

voteMovingAverages :: Double -> Maybe Double -> Maybe Double -> (Int, [Text])
voteMovingAverages closePx (Just s50) (Just s200)
  | closePx > s50 && s50 > s200 =
      (1, ["Golden zone: close " <> fmt2 closePx <> " > SMA50 " <> fmt2 s50 <> " > SMA200 " <> fmt2 s200])
  | closePx < s50 && s50 < s200 =
      (-1, ["Death zone: close " <> fmt2 closePx <> " < SMA50 " <> fmt2 s50 <> " < SMA200 " <> fmt2 s200])
  | otherwise =
      (0, ["MA mixed: close " <> fmt2 closePx <> ", SMA50 " <> fmt2 s50 <> ", SMA200 " <> fmt2 s200])
voteMovingAverages closePx (Just s50) Nothing
  | closePx > s50 = (0, ["Close " <> fmt2 closePx <> " > SMA50 " <> fmt2 s50 <> " (uptrend)"])
  | otherwise = (0, ["Close " <> fmt2 closePx <> " < SMA50 " <> fmt2 s50 <> " (downtrend)"])
voteMovingAverages _ _ _ = (0, [])

voteVolumeSpike :: IndicatorSnapshot -> (Int, [Text])
voteVolumeSpike ind
  | not ind.volumeSpike = (0, [])
  | otherwise =
      let direction :: Int
          direction = case ind.macdHistogram of
            Just h -> if h > 0 then 1 else -1
            Nothing -> case ind.sma50 of
              Just s50 -> if ind.close > s50 then 1 else -1
              Nothing -> 0
       in case compare direction 0 of
            GT -> (1, ["Volume spike confirming bullish move \x2191"])
            LT -> (-1, ["Volume spike confirming bearish move \x2193"])
            EQ -> (0, ["Volume spike \x2014 direction unclear"])

fmt1, fmt2, fmt4 :: Double -> Text
fmt1 x = T.pack (showFFloat (Just 1) x "")
fmt2 x = T.pack (showFFloat (Just 2) x "")
fmt4 x = T.pack (showFFloat (Just 4) x "")

-- | Format integer thresholds like 30 as "30" rather than "30.0" (matching Python's config ints).
fmtThreshold :: Double -> Text
fmtThreshold x
  | fromIntegral (round x :: Int) == x = T.pack (show (round x :: Int))
  | otherwise = fmt1 x
