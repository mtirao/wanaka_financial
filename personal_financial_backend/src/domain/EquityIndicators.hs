{-# LANGUAGE BangPatterns #-}

-- | Pure technical indicator calculations over chronological OHLCV bars.
-- Port of @equity-insights/src/equity_insights/indicators.py@.
module EquityIndicators
  ( OhlcvBar (..),
    IndicatorConfig (..),
    defaultIndicatorConfig,
    IndicatorSnapshot (..),
    computeIndicators,
  )
where

import Data.List (scanl')
import Data.Text (Text)

-- | Minimal daily price/volume bar (oldest -> newest).
data OhlcvBar = OhlcvBar
  { close :: Double,
    volume :: Double
  }
  deriving stock (Eq, Show)

-- | Window lengths and thresholds matching equity-insights' config.yaml defaults.
data IndicatorConfig = IndicatorConfig
  { rsiWindow :: Int,
    macdFast :: Int,
    macdSlow :: Int,
    macdSignal :: Int,
    bbWindow :: Int,
    bbStd :: Double,
    smaShort :: Int,
    smaLong :: Int,
    volumeWindow :: Int,
    volumeSpikeMultiplier :: Double
  }
  deriving stock (Eq, Show)

defaultIndicatorConfig :: IndicatorConfig
defaultIndicatorConfig =
  IndicatorConfig
    { rsiWindow = 14,
      macdFast = 12,
      macdSlow = 26,
      macdSignal = 9,
      bbWindow = 20,
      bbStd = 2.0,
      smaShort = 50,
      smaLong = 200,
      volumeWindow = 20,
      volumeSpikeMultiplier = 1.5
    }

-- | Latest computed indicator values for a single ticker; 'Nothing' means
-- insufficient history (or undefined ratio, e.g. flat Bollinger Bands).
data IndicatorSnapshot = IndicatorSnapshot
  { ticker :: Text,
    close :: Double,
    volume :: Double,
    rsi :: Maybe Double,
    macdLine :: Maybe Double,
    macdSignal :: Maybe Double,
    macdHistogram :: Maybe Double,
    bbUpper :: Maybe Double,
    bbMiddle :: Maybe Double,
    bbLower :: Maybe Double,
    bbPctB :: Maybe Double,
    sma50 :: Maybe Double,
    sma200 :: Maybe Double,
    volumeAvg20d :: Maybe Double,
    volumeSpike :: Bool
  }
  deriving stock (Eq, Show)

-- | Compute all indicators from a chronological list of OHLCV bars.
-- Returns 'Nothing' when the bar list is empty.
computeIndicators :: IndicatorConfig -> Text -> [OhlcvBar] -> Maybe IndicatorSnapshot
computeIndicators cfg sym bars = case lastMaybe bars of
  Nothing -> Nothing
  Just latest ->
    let closes = map (.close) bars
        volumes = map (.volume) bars
        nCloses = length closes
        nVols = length volumes

        mRsi = computeRsi cfg.rsiWindow closes nCloses
        (mMacdLine, mMacdSig, mMacdHist) = computeMacd cfg.macdFast cfg.macdSlow cfg.macdSignal closes nCloses
        (mBbUpper, mBbMiddle, mBbLower, mBbPctB) = computeBollinger cfg.bbWindow cfg.bbStd closes nCloses latest.close
        mSmaShort = computeSma cfg.smaShort closes nCloses
        mSmaLong = computeSma cfg.smaLong closes nCloses
        mVolAvg = computeSma cfg.volumeWindow volumes nVols
        isVolSpike = maybe False (\avgV -> latest.volume > avgV * cfg.volumeSpikeMultiplier) mVolAvg
     in Just
          IndicatorSnapshot
            { ticker = sym,
              close = latest.close,
              volume = latest.volume,
              rsi = mRsi,
              macdLine = mMacdLine,
              macdSignal = mMacdSig,
              macdHistogram = mMacdHist,
              bbUpper = mBbUpper,
              bbMiddle = mBbMiddle,
              bbLower = mBbLower,
              bbPctB = mBbPctB,
              sma50 = mSmaShort,
              sma200 = mSmaLong,
              volumeAvg20d = mVolAvg,
              volumeSpike = isVolSpike
            }

-- -------------------------------------------------------------- indicators

-- | Wilder's RSI (ewm with alpha = 1 / window, adjust = False), matching @ta.momentum.rsi@.
computeRsi :: Int -> [Double] -> Int -> Maybe Double
computeRsi window closes n
  | window <= 0 || n < window + 1 = Nothing
  | otherwise =
      let diffs = zipWith (-) (drop 1 closes) closes
          -- pandas diff(1) has NaN at index 0, which where(..., 0.0) maps to 0.0
          ups = 0.0 : map (\d -> if d > 0 then d else 0.0) diffs
          downs = 0.0 : map (\d -> if d < 0 then negate d else 0.0) diffs
          alpha = 1.0 / fromIntegral window
       in case (lastMaybe (ewm alpha ups), lastMaybe (ewm alpha downs)) of
            (Just emaUp, Just emaDown)
              | emaDown == 0 && emaUp == 0 -> Nothing
              | emaDown == 0 -> Just 100.0
              | otherwise -> Just (100.0 - 100.0 / (1.0 + emaUp / emaDown))
            _ -> Nothing

-- | MACD line, signal line, and histogram, matching @ta.trend.MACD@.
computeMacd :: Int -> Int -> Int -> [Double] -> Int -> (Maybe Double, Maybe Double, Maybe Double)
computeMacd fast slow sig closes n
  | fast <= 0 || slow <= 0 || sig <= 0 || n < slow + sig = (Nothing, Nothing, Nothing)
  | otherwise =
      let emaFast = ewm (spanAlpha fast) closes
          emaSlow = ewm (spanAlpha slow) closes
          macdValid = zipWith (-) (drop (slow - 1) emaFast) (drop (slow - 1) emaSlow)
          sigSeries = ewm (spanAlpha sig) macdValid
       in case (lastMaybe macdValid, lastMaybe sigSeries) of
            (Just ml, Just ms) -> (Just ml, Just ms, Just (ml - ms))
            _ -> (Nothing, Nothing, Nothing)

-- | Bollinger Bands (population std dev, ddof = 0) and %B, matching @ta.volatility.BollingerBands@.
computeBollinger :: Int -> Double -> [Double] -> Int -> Double -> (Maybe Double, Maybe Double, Maybe Double, Maybe Double)
computeBollinger window stdDev closes n latestClose
  | window <= 0 || n < window = (Nothing, Nothing, Nothing, Nothing)
  | otherwise =
      let ws = drop (n - window) closes
          mavg = mean ws
          variance = mean (map (\x -> let d = x - mavg in d * d) ws)
          mstd = sqrt variance
          upper = mavg + stdDev * mstd
          lower = mavg - stdDev * mstd
          width = upper - lower
          pctB = if width == 0 then Nothing else Just ((latestClose - lower) / width)
       in (Just upper, Just mavg, Just lower, pctB)

-- | Simple moving average over the trailing @window@ values.
computeSma :: Int -> [Double] -> Int -> Maybe Double
computeSma window xs n
  | window <= 0 || n < window = Nothing
  | otherwise = Just (mean (drop (n - window) xs))

-- ----------------------------------------------------------------- helpers

spanAlpha :: Int -> Double
spanAlpha spanLen = 2.0 / (fromIntegral spanLen + 1.0)

-- | Exponentially weighted moving average with @adjust = False@.
ewm :: Double -> [Double] -> [Double]
ewm _ [] = []
ewm alpha (x : xs) = scanl' (\prev curr -> alpha * curr + (1.0 - alpha) * prev) x xs

mean :: [Double] -> Double
mean xs =
  let (total, count) = foldl' (\(!acc, !k) v -> (acc + v, k + (1 :: Int))) (0.0, 0) xs
   in if count == 0 then 0.0 else total / fromIntegral count

lastMaybe :: [a] -> Maybe a
lastMaybe = foldl' (\_ x -> Just x) Nothing
