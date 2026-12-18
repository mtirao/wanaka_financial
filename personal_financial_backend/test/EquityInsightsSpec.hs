module EquityInsightsSpec (spec) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.Async (replicateConcurrently)
import Control.Exception (SomeException, try)
import Data.Aeson (Value (..), decode, encode)
import qualified Data.Aeson.KeyMap as KM
import Data.IORef (atomicModifyIORef', newIORef, readIORef, writeIORef)
import Data.Maybe (isJust)
import Data.Text (Text)
import qualified Data.Text as T
import Data.Time (UTCTime (..), addUTCTime, fromGregorian)
import qualified Data.UUID as UUID
import Data.Word (Word32)
import Rel8 (Result)
import Servant (ServerError (..), runHandler)
import Test.Hspec

import AnthropicClient (buildPrompt, parseAnthropicResponse)
import EquityCache
  ( CacheLookupResult (..),
    cacheInsertAt,
    cacheInsertWithStaleAt,
    cacheLookupAt,
    cacheLookupWithStaleAt,
    cacheSize,
    mapConcurrentlyBounded,
    newSingleFlight,
    newTtlCache,
    singleFlight,
  )
import EquityController (analyzeEquityHandler, extractEquityTickers, normalizeTicker)
import EquityIndicators
  ( IndicatorSnapshot (..),
    OhlcvBar (..),
    computeIndicators,
    defaultIndicatorConfig,
  )
import EquityInsightDTO (EquityInsightDTO (..))
import EquityService
  ( AiQuotaExceeded (..),
    EquityConfig (..),
    EquityServiceError (..),
    analyzeTickers,
    analyzeTickersForUser,
    defaultEquityConfig,
    newStubEquityEnv,
    newStubEquityEnvWithClock,
    newStubEquityEnvWithRichFetch,
    staleMarketDataNotice,
  )
import EquitySignals
  ( EquitySignal (..),
    SignalEvaluation (..),
    computeSignal,
    defaultSignalConfig,
  )
import MarketDataProvider (MarketDataError (..), MarketDataErrorKind (..))
import Tables (Asset (..))
import YahooFinanceClient (parseYahooChart, yahooChartUrl)

-- ---------------------------------------------------------------- fixtures

makeBars :: [Double] -> Maybe [Double] -> [OhlcvBar]
makeBars closes mVols =
  let vols = case mVols of
        Just vs -> vs
        Nothing -> replicate (length closes) 1000000.0
   in zipWith OhlcvBar closes vols

trendingUp :: Int -> Double -> [OhlcvBar]
trendingUp n start = makeBars [start + fromIntegral i * 0.5 | i <- [0 .. n - 1]] Nothing

trendingDown :: Int -> Double -> [OhlcvBar]
trendingDown n start = makeBars [start - fromIntegral i * 0.5 | i <- [0 .. n - 1]] Nothing

flatBars :: Int -> Double -> [OhlcvBar]
flatBars n px = makeBars (replicate n px) Nothing

neutralInd :: IndicatorSnapshot
neutralInd =
  IndicatorSnapshot
    { ticker = "TEST",
      close = 150.0,
      volume = 1000000.0,
      rsi = Just 50.0,
      macdLine = Just 0.0,
      macdSignal = Just 0.0,
      macdHistogram = Just 0.0,
      bbUpper = Just 160.0,
      bbMiddle = Just 150.0,
      bbLower = Just 140.0,
      bbPctB = Just 0.5,
      sma50 = Just 150.0,
      sma200 = Just 150.0,
      volumeAvg20d = Just 1000000.0,
      volumeSpike = False
    }

spec :: Spec
spec = describe "Equity Insights migration" $ do
  describe "EquityIndicators.computeIndicators" $ do
    it "returns Nothing for empty bar list" $ do
      computeIndicators defaultIndicatorConfig "TEST" [] `shouldBe` Nothing

    it "computes RSI > 50 for a rising trend and Nothing for insufficient rows" $ do
      case computeIndicators defaultIndicatorConfig "TEST" (trendingUp 50 100.0) of
        Nothing -> expectationFailure "expected Just IndicatorSnapshot"
        Just ind -> ind.rsi `shouldSatisfy` maybe False (> 50.0)

      case computeIndicators defaultIndicatorConfig "TEST" (makeBars (replicate 5 100.0) Nothing) of
        Nothing -> expectationFailure "expected Just IndicatorSnapshot"
        Just ind -> ind.rsi `shouldBe` Nothing

      case computeIndicators defaultIndicatorConfig "TEST" (trendingDown 50 200.0) of
        Nothing -> expectationFailure "expected Just IndicatorSnapshot"
        Just ind -> ind.rsi `shouldSatisfy` maybe False (< 50.0)

    it "computes MACD when history >= slow + signal and Nothing otherwise" $ do
      case computeIndicators defaultIndicatorConfig "TEST" (trendingUp 60 100.0) of
        Nothing -> expectationFailure "expected Just"
        Just ind -> do
          ind.macdLine `shouldSatisfy` isJust
          ind.macdSignal `shouldSatisfy` isJust
          ind.macdHistogram `shouldSatisfy` isJust

      case computeIndicators defaultIndicatorConfig "TEST" (trendingUp 30 100.0) of
        Nothing -> expectationFailure "expected Just"
        Just ind -> ind.macdHistogram `shouldBe` Nothing

    it "computes Bollinger Bands with upper > lower on trending prices and Nothing %B on flat prices" $ do
      case computeIndicators defaultIndicatorConfig "TEST" (trendingUp 30 100.0) of
        Nothing -> expectationFailure "expected Just"
        Just ind -> do
          case (ind.bbUpper, ind.bbLower) of
            (Just u, Just l) -> u `shouldSatisfy` (> l)
            _ -> expectationFailure "expected Just bbUpper and bbLower"
          ind.bbPctB `shouldSatisfy` isJust

      case computeIndicators defaultIndicatorConfig "TEST" (flatBars 30 150.0) of
        Nothing -> expectationFailure "expected Just"
        Just ind -> ind.bbPctB `shouldBe` Nothing

    it "computes SMA-50 at 50+ rows and SMA-200 only at 200+ rows" $ do
      case computeIndicators defaultIndicatorConfig "TEST" (trendingUp 100 100.0) of
        Nothing -> expectationFailure "expected Just"
        Just ind -> do
          ind.sma50 `shouldSatisfy` isJust
          ind.sma200 `shouldBe` Nothing

      case computeIndicators defaultIndicatorConfig "TEST" (trendingUp 210 100.0) of
        Nothing -> expectationFailure "expected Just"
        Just ind -> ind.sma200 `shouldSatisfy` isJust

    it "detects volume spikes above 1.5x rolling average and ignores normal volume" $ do
      let spikeBars = makeBars (replicate 25 100.0) (Just (replicate 24 1000000.0 ++ [3000000.0]))
      case computeIndicators defaultIndicatorConfig "TEST" spikeBars of
        Nothing -> expectationFailure "expected Just"
        Just ind -> ind.volumeSpike `shouldBe` True

      case computeIndicators defaultIndicatorConfig "TEST" (flatBars 30 150.0) of
        Nothing -> expectationFailure "expected Just"
        Just ind -> ind.volumeSpike `shouldBe` False

  describe "EquitySignals.computeSignal" $ do
    it "votes bullish on oversold RSI and bearish on overbought RSI" $ do
      (computeSignal defaultSignalConfig neutralInd {rsi = Just 25.0}).score `shouldSatisfy` (>= 1)
      (computeSignal defaultSignalConfig neutralInd {rsi = Just 75.0}).score `shouldSatisfy` (<= -1)

    it "votes bullish on positive MACD histogram and bearish on negative" $ do
      (computeSignal defaultSignalConfig neutralInd {macdHistogram = Just 0.5}).score `shouldSatisfy` (>= 1)
      (computeSignal defaultSignalConfig neutralInd {macdHistogram = Just (-0.5)}).score `shouldSatisfy` (<= -1)

    it "votes bullish below lower Bollinger Band and bearish above upper" $ do
      (computeSignal defaultSignalConfig neutralInd {bbPctB = Just (-0.1)}).score `shouldSatisfy` (>= 1)
      (computeSignal defaultSignalConfig neutralInd {bbPctB = Just 1.1}).score `shouldSatisfy` (<= -1)

    it "votes bullish in golden zone and bearish in death zone" $ do
      (computeSignal defaultSignalConfig neutralInd {close = 160.0, sma50 = Just 150.0, sma200 = Just 140.0}).score
        `shouldSatisfy` (>= 1)
      (computeSignal defaultSignalConfig neutralInd {close = 120.0, sma50 = Just 130.0, sma200 = Just 140.0}).score
        `shouldSatisfy` (<= -1)

    it "produces BUY, SELL, and HOLD composite signals with non-empty reasons" $ do
      let bullish =
            computeSignal
              defaultSignalConfig
              neutralInd
                { rsi = Just 25.0,
                  macdHistogram = Just 0.5,
                  bbPctB = Just (-0.1),
                  close = 160.0,
                  sma50 = Just 150.0,
                  sma200 = Just 140.0
                }
          bearish =
            computeSignal
              defaultSignalConfig
              neutralInd
                { rsi = Just 75.0,
                  macdHistogram = Just (-0.5),
                  bbPctB = Just 1.1,
                  close = 120.0,
                  sma50 = Just 130.0,
                  sma200 = Just 140.0
                }
          neutral = computeSignal defaultSignalConfig neutralInd
      bullish.signal `shouldBe` SignalBuy
      bearish.signal `shouldBe` SignalSell
      neutral.signal `shouldBe` SignalHold
      neutral.reasons `shouldSatisfy` (not . null)

    it "amplifies directional bias on volume spikes" $ do
      let noSpike = computeSignal defaultSignalConfig neutralInd {macdHistogram = Just 0.5, volumeSpike = False}
          withSpike = computeSignal defaultSignalConfig neutralInd {macdHistogram = Just 0.5, volumeSpike = True}
      withSpike.score `shouldSatisfy` (> noSpike.score)

  describe "YahooFinanceClient" $ do
    it "percent-encodes ticker symbols in chart URLs" $ do
      yahooChartUrl "query1.finance.yahoo.com" "^GSPC" "6mo" "1d"
        `shouldBe` "https://query1.finance.yahoo.com/v8/finance/chart/%5EGSPC?range=6mo&interval=1d"
      yahooChartUrl "query1.finance.yahoo.com" "BBVA.MC" "6mo" "1d"
        `shouldBe` "https://query1.finance.yahoo.com/v8/finance/chart/BBVA.MC?range=6mo&interval=1d"

    it "parses chart JSON preferring adjclose over close and skipping null bars" $ do
      let payload =
            "{\"chart\":{\"result\":[{\"indicators\":{\"quote\":[{\"close\":[100.0,null,105.0],\"volume\":[1000,null,2500]}],\"adjclose\":[{\"adjclose\":[99.5,null,104.5]}]}}],\"error\":null}}"
      parseYahooChart payload
        `shouldBe` Right
          [ OhlcvBar {close = 99.5, volume = 1000.0},
            OhlcvBar {close = 104.5, volume = 2500.0}
          ]

    it "falls back to raw close when adjclose is missing and reports Yahoo error payloads" $ do
      let noAdj =
            "{\"chart\":{\"result\":[{\"indicators\":{\"quote\":[{\"close\":[12.5,13.0],\"volume\":[null,500]}]}}],\"error\":null}}"
          errPayload =
            "{\"chart\":{\"result\":null,\"error\":{\"code\":\"Not Found\",\"description\":\"No data found\"}}}"
      parseYahooChart noAdj
        `shouldBe` Right
          [ OhlcvBar {close = 12.5, volume = 0.0},
            OhlcvBar {close = 13.0, volume = 500.0}
          ]
      parseYahooChart errPayload `shouldBe` Left "No data found"

  describe "AnthropicClient" $ do
    it "builds a prompt containing ticker, signal, indicators, and reasons" $ do
      let ev = computeSignal defaultSignalConfig neutralInd {ticker = "AAPL", rsi = Just 28.4}
          prompt = buildPrompt ev
      prompt `shouldSatisfy` T.isInfixOf "AAPL"
      prompt `shouldSatisfy` T.isInfixOf "28.4"
      prompt `shouldSatisfy` T.isInfixOf "HOLD"

    it "extracts concatenated text blocks and handles refusal / empty content" $ do
      let okBody = "{\"stop_reason\":\"end_turn\",\"content\":[{\"type\":\"thinking\",\"text\":\"skip\"},{\"type\":\"text\",\"text\":\"Line 1. \"},{\"type\":\"text\",\"text\":\"Line 2.\"}]}"
          refusalBody = "{\"stop_reason\":\"refusal\",\"content\":[{\"type\":\"text\",\"text\":\"nope\"}]}"
      parseAnthropicResponse okBody `shouldBe` Right (Just "Line 1. Line 2.")
      parseAnthropicResponse refusalBody `shouldBe` Right Nothing

  describe "EquityCache and bounded concurrency" $ do
    it "returns cached entries before TTL, expires them after TTL, and evicts oldest above maxEntries" $ do
      cache <- newTtlCache
      let t0 = UTCTime (fromGregorian 2026 12 9) 0
          tMid = addUTCTime 100 t0
          tExp = addUTCTime 301 t0
      cacheInsertAt t0 300 2 ("AAPL" :: Text) (1 :: Int) cache
      cacheInsertAt (addUTCTime 10 t0) 300 2 "MSFT" 2 cache
      cacheLookupAt tMid "AAPL" cache `shouldReturn` Just 1
      -- Adding a 3rd entry evicts the soonest-to-expire ("AAPL")
      cacheInsertAt (addUTCTime 20 t0) 300 2 "NVDA" 3 cache
      cacheSize cache `shouldReturn` 2
      cacheLookupAt tMid "AAPL" cache `shouldReturn` Nothing
      cacheLookupAt tMid "MSFT" cache `shouldReturn` Just 2
      cacheLookupAt tMid "NVDA" cache `shouldReturn` Just 3
      -- After TTL, entries expire
      cacheLookupAt (addUTCTime 350 t0) "NVDA" cache `shouldReturn` Nothing
      cacheLookupAt tExp "MSFT" cache `shouldReturn` Just 2 -- expires at t0 + 310

    it "mapConcurrentlyBounded preserves order and never exceeds the concurrency limit" $ do
      activeRef <- newIORef (0 :: Int)
      peakRef <- newIORef (0 :: Int)
      let work x = do
            cur <- atomicModifyIORef' activeRef (\n -> let n' = n + 1 in (n', n'))
            atomicModifyIORef' peakRef (\p -> (max p cur, ()))
            threadDelay 15000
            atomicModifyIORef' activeRef (\n -> (n - 1, ()))
            pure (x * 2 :: Int)
      res <- mapConcurrentlyBounded 2 work [1 .. 8]
      res `shouldBe` [2, 4, 6, 8, 10, 12, 14, 16]
      peak <- readIORef peakRef
      peak `shouldSatisfy` (<= 2)

    it "singleFlight coalesces concurrent callers for the same key into 1 execution and recovers after exceptions" $ do
      sf <- newSingleFlight
      callsRef <- newIORef (0 :: Int)
      results <- replicateConcurrently 10 $
        singleFlight sf ("AAPL" :: Text) $ do
          _ <- atomicModifyIORef' callsRef (\n -> (n + 1, ()))
          threadDelay 30000
          pure (42 :: Int)
      results `shouldBe` replicate 10 42
      readIORef callsRef `shouldReturn` 1

      -- Failing leader cleans up so subsequent calls succeed
      errRes <- try (singleFlight sf "BOOM" (fail "boom")) :: IO (Either SomeException Int)
      errRes `shouldSatisfy` isLeft
      singleFlight sf "BOOM" (pure 99) `shouldReturn` 99

    it "cacheLookupWithStaleAt distinguishes fresh, stale (within grace), and expired entries" $ do
      cache <- newTtlCache
      let t0 = UTCTime (fromGregorian 2026 12 18) 0
      cacheInsertWithStaleAt t0 60 3600 10 ("AAPL" :: Text) (123 :: Int) cache
      cacheLookupWithStaleAt (addUTCTime 30 t0) 3600 "AAPL" cache `shouldReturn` CacheFresh 123
      cacheLookupWithStaleAt (addUTCTime 120 t0) 3600 "AAPL" cache `shouldReturn` CacheStale 123
      cacheLookupWithStaleAt (addUTCTime 3700 t0) 3600 "AAPL" cache `shouldReturn` CacheMiss

  describe "EquityService & EquityController" $ do
    it "validates and normalizes ticker symbols" $ do
      normalizeTicker " aapl " `shouldBe` Right "AAPL"
      normalizeTicker "bbva.mc" `shouldBe` Right "BBVA.MC"
      normalizeTicker "brk-b" `shouldBe` Right "BRK-B"
      normalizeTicker "^gspc" `shouldBe` Right "^GSPC"
      normalizeTicker "   " `shouldSatisfy` isLeft
      normalizeTicker "AAPL;DROP" `shouldSatisfy` isLeft
      normalizeTicker (T.replicate 21 "A") `shouldSatisfy` isLeft

    it "extracts deduplicated uppercase tickers from equity assets preserving order" $ do
      let ts = UTCTime (fromGregorian 2026 12 9) 0
          mkAsset :: Word32 -> Text -> Asset Result
          mkAsset n sym =
            Asset
              { assetId = UUID.fromWords 0 0 0 n,
                userId = "u1",
                kind = "asset",
                name = sym,
                category = "equity",
                currency = "USD",
                notes = Nothing,
                quantity = Just 10,
                createdAt = ts,
                updatedAt = ts
              }
          assets = [mkAsset 1 " aapl ", mkAsset 2 "bbva.mc", mkAsset 3 "AAPL", mkAsset 4 "   ", mkAsset 5 "YPFD.BA"]
      extractEquityTickers assets `shouldBe` ["AAPL", "BBVA.MC", "YPFD.BA"]

    it "caches bars and AI summaries across repeated calls and serializes camelCase JSON" $ do
      fetchCount <- newIORef (0 :: Int)
      aiCount <- newIORef (0 :: Int)
      env <-
        newStubEquityEnv
          defaultEquityConfig
          ( \sym _ _ -> do
              atomicModifyIORef' fetchCount (\n -> (n + 1, ()))
              if sym == "AAPL"
                then pure (Right (trendingUp 60 100.0))
                else pure (Left "not found")
          )
          ( \_ _ ev -> do
              atomicModifyIORef' aiCount (\n -> (n + 1, ()))
              pure (Right (Just ("Summary for " <> ev.ticker)))
          )
          (\_ -> pure (Just "test-api-key"))

      -- First call without AI
      r1 <- analyzeTickers env False ["AAPL", "UNKNOWN"]
      length r1 `shouldBe` 1
      readIORef fetchCount `shouldReturn` 2 -- AAPL (cached) + UNKNOWN (failed, not cached)

      -- Second call with AI reuses cached AAPL bars and caches AI summary
      r2 <- analyzeTickers env True ["AAPL"]
      r3 <- analyzeTickers env True ["AAPL"]
      r2 `shouldBe` r3
      readIORef fetchCount `shouldReturn` 2 -- AAPL served from bars cache!
      readIORef aiCount `shouldReturn` 1 -- AI summary served from AI cache on r3!
      case r3 of
        [dto] -> do
          dto.ticker `shouldBe` "AAPL"
          dto.aiSummary `shouldBe` Just "Summary for AAPL"
          dto.aiNote `shouldBe` Nothing
          -- Verify camelCase keys in serialized JSON
          case decode (encode dto) of
            Just (Object o) -> do
              KM.member "aiSummary" o `shouldBe` True
              KM.member "aiNote" o `shouldBe` True
              KM.member "ai_summary" o `shouldBe` False
              case KM.lookup "indicators" o of
                Just (Object indObj) -> do
                  KM.member "macdHistogram" indObj `shouldBe` True
                  KM.member "bbPctB" indObj `shouldBe` True
                  KM.member "sma50" indObj `shouldBe` True
                  KM.member "sma200" indObj `shouldBe` True
                  KM.member "volumeAvg20d" indObj `shouldBe` True
                  KM.member "volumeSpike" indObj `shouldBe` True
                  KM.member "macd_histogram" indObj `shouldBe` False
                _ -> expectationFailure "expected indicators object"
            _ -> expectationFailure "expected JSON object"
        _ -> expectationFailure "expected single result"

    it "populates aiNote when API key is missing or AI is disabled" $ do
      envNoKey <-
        newStubEquityEnv
          defaultEquityConfig
          (\_ _ _ -> pure (Right (trendingUp 60 100.0)))
          (\_ _ _ -> pure (Right (Just "should not be called")))
          (\_ -> pure Nothing)
      resNoKey <- analyzeTickers envNoKey True ["AAPL"]
      case resNoKey of
        [dto] -> do
          dto.aiSummary `shouldBe` Nothing
          dto.aiNote `shouldSatisfy` maybe False (T.isInfixOf "ANTHROPIC_API_KEY")
        _ -> expectationFailure "expected 1 result"

      envDisabled <-
        newStubEquityEnv
          defaultEquityConfig {aiEnabled = False}
          (\_ _ _ -> pure (Right (trendingUp 60 100.0)))
          (\_ _ _ -> pure (Right (Just "should not be called")))
          (\_ -> pure (Just "secret"))
      resDisabled <- analyzeTickers envDisabled True ["AAPL"]
      case resDisabled of
        [dto] -> do
          dto.aiSummary `shouldBe` Nothing
          dto.aiNote `shouldSatisfy` maybe False (T.isInfixOf "disabled")
        _ -> expectationFailure "expected 1 result"

    it "analyzeEquityHandler returns 400 INVALID_TICKER and 404 EQUITY_DATA_NOT_FOUND appropriately" $ do
      env <-
        newStubEquityEnv
          defaultEquityConfig
          (\_ _ _ -> pure (Left "not found"))
          (\_ _ _ -> pure (Right Nothing))
          (\_ -> pure Nothing)
      rBad <- runHandler (analyzeEquityHandler env "u1" "bad ticker!" Nothing)
      case rBad of
        Left err -> errHTTPCode err `shouldBe` 400
        Right _ -> expectationFailure "expected 400"

      rMissing <- runHandler (analyzeEquityHandler env "u1" "NOPE" Nothing)
      case rMissing of
        Left err -> errHTTPCode err `shouldBe` 404
        Right _ -> expectationFailure "expected 404"

    it "uses a 30-minute default cache TTL and coalesces concurrent Yahoo Finance and Claude calls" $ do
      defaultEquityConfig.cacheTtlSeconds `shouldBe` 1800
      fetchCount <- newIORef (0 :: Int)
      aiCount <- newIORef (0 :: Int)
      env <-
        newStubEquityEnv
          defaultEquityConfig
          ( \_ _ _ -> do
              _ <- atomicModifyIORef' fetchCount (\n -> (n + 1, ()))
              threadDelay 30000
              pure (Right (trendingUp 60 100.0))
          )
          ( \_ _ ev -> do
              _ <- atomicModifyIORef' aiCount (\n -> (n + 1, ()))
              threadDelay 30000
              pure (Right (Just ("Summary for " <> ev.ticker)))
          )
          (\_ -> pure (Just "test-api-key"))
      results <- replicateConcurrently 8 (analyzeTickers env True ["AAPL"])
      length results `shouldBe` 8
      all ((== 1) . length) results `shouldBe` True
      readIORef fetchCount `shouldReturn` 1
      readIORef aiCount `shouldReturn` 1

    it "enforces per-user hourly and daily AI quotas, exempts cache hits, and isolates users" $ do
      let t0 = UTCTime (fromGregorian 2026 12 18) 36000
      clockRef <- newIORef t0
      aiCount <- newIORef (0 :: Int)
      let cfg = defaultEquityConfig {aiQuotaHourly = 2, aiQuotaDaily = 3}
      env <-
        newStubEquityEnvWithClock
          cfg
          (\_ _ _ -> pure (Right (trendingUp 60 100.0)))
          ( \_ _ ev -> do
              _ <- atomicModifyIORef' aiCount (\n -> (n + 1, ()))
              pure (Right (Just ("AI " <> ev.ticker)))
          )
          (\_ -> pure (Just "test-api-key"))
          (readIORef clockRef)

      -- User 1 consumes 2 uncached tickers (reaches hourly limit of 2)
      r1 <- analyzeTickersForUser env "user-1" True ["AAPL"]
      r2 <- analyzeTickersForUser env "user-1" True ["MSFT"]
      r1 `shouldSatisfy` isRight
      r2 `shouldSatisfy` isRight
      readIORef aiCount `shouldReturn` 2

      -- Cached ticker ("AAPL") does NOT consume quota
      rCached <- analyzeTickersForUser env "user-1" True ["AAPL"]
      rCached `shouldSatisfy` isRight
      readIORef aiCount `shouldReturn` 2

      -- Non-AI request for an uncached ticker is never quota-limited
      rNoAi <- analyzeTickersForUser env "user-1" False ["NVDA"]
      rNoAi `shouldSatisfy` isRight

      -- 3rd uncached AI ticker for user-1 in same hour fails with 429 AI_QUOTA_EXCEEDED
      rBlocked <- runHandler (analyzeEquityHandler env "user-1" "NVDA" (Just True))
      case rBlocked of
        Left err -> do
          errHTTPCode err `shouldBe` 429
          lookup "Retry-After" (errHeaders err) `shouldSatisfy` isJust
          case decode (errBody err) of
            Just (Object o) -> KM.lookup "errorCode" o `shouldBe` Just (String "AI_QUOTA_EXCEEDED")
            _ -> expectationFailure "expected JSON ApiError body"
        Right _ -> expectationFailure "expected 429 AI_QUOTA_EXCEEDED"

      -- User 2 has an independent quota
      rUser2 <- analyzeTickersForUser env "user-2" True ["NVDA"]
      rUser2 `shouldSatisfy` isRight

      -- Advance past 1 hour: user-1 gets 1 more (reaching daily limit of 3), then blocked on 4th
      writeIORef clockRef (addUTCTime 3601 t0)
      r3 <- analyzeTickersForUser env "user-1" True ["GOOG"]
      r3 `shouldSatisfy` isRight
      rDailyBlocked <- analyzeTickersForUser env "user-1" True ["AMZN"]
      case rDailyBlocked of
        Left (EquityQuotaError q) -> do
          q.hourlyLimit `shouldBe` 2
          q.dailyLimit `shouldBe` 3
          q.retryAfterSeconds `shouldSatisfy` (> 3600)
        other -> expectationFailure ("expected EquityQuotaError, got: " <> show other)

    it "serves stale cached data (200 + degraded notice) on transient 429 and returns 503 MARKET_DATA_UNAVAILABLE when cold" $ do
      let t0 = UTCTime (fromGregorian 2026 12 18) 36000
      clockRef <- newIORef t0
      failMode <- newIORef False
      let cfg = defaultEquityConfig {cacheTtlSeconds = 60, staleCacheTtlSeconds = 3600}
      env <-
        newStubEquityEnvWithRichFetch
          cfg
          ( \sym _ _ -> do
              shouldFail <- readIORef failMode
              if shouldFail
                then pure (Left (MarketDataError "yahoo" (MarketDataRateLimited (Just 45)) "HTTP 429"))
                else
                  if sym == "AAPL"
                    then pure (Right (trendingUp 60 100.0))
                    else pure (Left (MarketDataError "yahoo" MarketDataNotFound "not found"))
          )
          (\_ _ _ -> pure (Right Nothing))
          (\_ -> pure Nothing)
          (readIORef clockRef)

      -- 1. Warm cache for AAPL at t0
      rWarm <- runHandler (analyzeEquityHandler env "u1" "AAPL" Nothing)
      rWarm `shouldSatisfy` isRight

      -- 2. Advance past fresh TTL (60s) into stale window (120s) while upstream returns 429
      writeIORef clockRef (addUTCTime 120 t0)
      writeIORef failMode True
      rDegraded <- runHandler (analyzeEquityHandler env "u1" "AAPL" Nothing)
      case rDegraded of
        Right dto -> do
          dto.ticker `shouldBe` "AAPL"
          dto.aiNote `shouldBe` Just staleMarketDataNotice
        Left err -> expectationFailure ("expected degraded 200 OK, got: " <> show err)

      -- 3. Cold uncached ticker ("MSFT") during 429 returns 503 MARKET_DATA_UNAVAILABLE + Retry-After
      rCold503 <- runHandler (analyzeEquityHandler env "u1" "MSFT" Nothing)
      case rCold503 of
        Left err -> do
          errHTTPCode err `shouldBe` 503
          lookup "Retry-After" (errHeaders err) `shouldBe` Just "45"
          case decode (errBody err) of
            Just (Object o) -> KM.lookup "errorCode" o `shouldBe` Just (String "MARKET_DATA_UNAVAILABLE")
            _ -> expectationFailure "expected JSON ApiError body"
        Right _ -> expectationFailure "expected 503 MARKET_DATA_UNAVAILABLE"

isLeft :: Either a b -> Bool
isLeft (Left _) = True
isLeft (Right _) = False

isRight :: Either a b -> Bool
isRight (Right _) = True
isRight (Left _) = False
