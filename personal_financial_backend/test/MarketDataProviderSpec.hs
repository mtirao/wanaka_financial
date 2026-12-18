module MarketDataProviderSpec (spec) where

import qualified Data.ByteString.Lazy.Char8 as BL8
import Data.IORef (atomicModifyIORef', newIORef, readIORef)
import qualified Data.Map.Strict as Map
import qualified Data.Text as T
import Data.Time (UTCTime (..), addUTCTime, fromGregorian)
import Test.Hspec

import EodhdClient (eodhdSymbol, eodhdUrl, parseEodhdResponse)
import EquityIndicators (OhlcvBar (..))
import MarketDataProvider
import TwelveDataClient (parseTwelveDataResponse, twelveDataUrl)

spec :: Spec
spec = describe "MarketDataProvider, TwelveData & EODHD" $ do
  let t0 = UTCTime (fromGregorian 2026 12 18) 36000
      sampleBars = [OhlcvBar 100.0 1000.0, OhlcvBar 101.5 1200.0]

  describe "parseProviderOrder" $ do
    it "resolves named presets and comma-separated custom provider chains" $ do
      parseProviderOrder "auto" `shouldBe` [ProviderYahoo, ProviderTwelveData, ProviderEodhd]
      parseProviderOrder "" `shouldBe` [ProviderYahoo, ProviderTwelveData, ProviderEodhd]
      parseProviderOrder "yahoo" `shouldBe` [ProviderYahoo]
      parseProviderOrder "twelvedata" `shouldBe` [ProviderTwelveData, ProviderYahoo, ProviderEodhd]
      parseProviderOrder "eodhd" `shouldBe` [ProviderEodhd, ProviderYahoo, ProviderTwelveData]
      parseProviderOrder "eodhd, twelvedata, eodhd" `shouldBe` [ProviderEodhd, ProviderTwelveData]
      parseProviderOrder "unknown" `shouldBe` [ProviderYahoo, ProviderTwelveData, ProviderEodhd]

  describe "TwelveDataClient" $ do
    it "builds time_series URLs with mapped intervals and outputsize" $ do
      twelveDataUrl "td-key" "AAPL" "6mo" "1d"
        `shouldBe` "https://api.twelvedata.com/time_series?symbol=AAPL&interval=1day&outputsize=140&order=ASC&apikey=td-key"
      twelveDataUrl "td-key" "BBVA.MC" "1y" "1wk"
        `shouldBe` "https://api.twelvedata.com/time_series?symbol=BBVA.MC&interval=1week&outputsize=265&order=ASC&apikey=td-key"

    it "parses string/numeric bars and classifies JSON 429 and 404 errors" $ do
      let okBody =
            BL8.pack
              "{\"status\":\"ok\",\"values\":[{\"datetime\":\"2026-12-17\",\"close\":\"243.50\",\"volume\":\"12345\"},{\"datetime\":\"2026-12-18\",\"close\":245.25,\"volume\":9000}]}"
          rlBody =
            BL8.pack
              "{\"status\":\"error\",\"code\":429,\"message\":\"You have run out of API credits for the current minute.\"}"
          notFoundBody =
            BL8.pack
              "{\"status\":\"error\",\"code\":404,\"message\":\"symbol not found\"}"
      parseTwelveDataResponse okBody `shouldBe` Right [OhlcvBar 243.5 12345.0, OhlcvBar 245.25 9000.0]
      case parseTwelveDataResponse rlBody of
        Left err -> err.errorKind `shouldBe` MarketDataRateLimited Nothing
        Right _ -> expectationFailure "expected MarketDataRateLimited"
      case parseTwelveDataResponse notFoundBody of
        Left err -> err.errorKind `shouldBe` MarketDataNotFound
        Right _ -> expectationFailure "expected MarketDataNotFound"

  describe "EodhdClient" $ do
    it "normalizes bare US tickers to .US while preserving exchange suffixes and indexes" $ do
      eodhdSymbol " aapl " `shouldBe` "AAPL.US"
      eodhdSymbol "BBVA.MC" `shouldBe` "BBVA.MC"
      eodhdSymbol "YPFD.BA" `shouldBe` "YPFD.BA"
      eodhdSymbol "^GSPC" `shouldBe` "^GSPC"

    it "builds EOD URLs and parses adjusted_close preferring it over raw close" $ do
      let today = fromGregorian 2026 12 18
      eodhdUrl today "eod-key" "AAPL" "6mo" "1d"
        `shouldBe` "https://eodhd.com/api/eod/AAPL.US?api_token=eod-key&fmt=json&order=a&period=d&from=2026-06-11"
      let okBody =
            BL8.pack
              "[{\"date\":\"2026-12-17\",\"close\":100.0,\"adjusted_close\":99.25,\"volume\":5000},{\"date\":\"2026-12-18\",\"close\":102.0,\"volume\":6000}]"
      parseEodhdResponse okBody `shouldBe` Right [OhlcvBar 99.25 5000.0, OhlcvBar 102.0 6000.0]

  describe "MarketDataMetrics & structured logging" $ do
    it "aggregates status counts, latency, and formats single-line ASCII log output" $ do
      metrics <- newMarketDataMetrics
      let ev1 = MarketDataEvent "yahoo" "query1.finance.yahoo.com" "AAPL" (Just 200) 120 "ok"
          ev2 = MarketDataEvent "yahoo" "query1.finance.yahoo.com" "MSFT" (Just 429) 85 "rate_limited"
          ev3 = MarketDataEvent "yahoo" "query2.finance.yahoo.com" "MSFT" (Just 503) 240 "upstream_5xx"
      _ <- recordMarketDataEvent t0 metrics ev1
      stats2 <- recordMarketDataEvent (addUTCTime 1 t0) metrics ev2
      stats3 <- recordMarketDataEvent (addUTCTime 2 t0) metrics ev3

      stats3.totalRequests `shouldBe` 3
      stats3.successCount `shouldBe` 1
      stats3.rateLimited429Count `shouldBe` 1
      stats3.server5xxCount `shouldBe` 1
      stats3.totalLatencyMs `shouldBe` 445
      stats3.maxLatencyMs `shouldBe` 240
      stats3.last429At `shouldBe` Just (addUTCTime 1 t0)

      let line = formatMarketDataLog ev2 stats2
      line `shouldSatisfy` T.isInfixOf "[market-data] WARN"
      line `shouldSatisfy` T.isInfixOf "provider=yahoo"
      line `shouldSatisfy` T.isInfixOf "status=429"
      line `shouldSatisfy` T.isInfixOf "latency_ms=85"
      line `shouldSatisfy` T.isInfixOf "total_429=1"

      allStats <- readMarketDataMetrics metrics
      Map.member "yahoo" allStats `shouldBe` True

  describe "runProviderChainAt" $ do
    it "falls back from throttled Yahoo (429) to Twelve Data, skips Yahoo during cooldown, and retries after cooldown" $ do
      yahooCalls <- newIORef (0 :: Int)
      tdCalls <- newIORef (0 :: Int)
      tracker <- newCooldownTracker
      let yahooProv =
            MarketDataProvider
              { providerId = ProviderYahoo,
                providerLabel = "yahoo",
                fetchBars = \_ _ _ -> do
                  n <- atomicModifyIORef' yahooCalls (\c -> (c + 1, c + 1))
                  pure $
                    if n == 1
                      then Left (MarketDataError "yahoo" (MarketDataRateLimited (Just 45)) "HTTP 429")
                      else Right sampleBars
              }
          tdProv =
            MarketDataProvider
              { providerId = ProviderTwelveData,
                providerLabel = "twelvedata",
                fetchBars = \_ _ _ -> do
                  _ <- atomicModifyIORef' tdCalls (\c -> (c + 1, ()))
                  pure (Right sampleBars)
              }
          unconfiguredEodhd =
            MarketDataProvider
              { providerId = ProviderEodhd,
                providerLabel = "eodhd",
                fetchBars = \_ _ _ -> pure (Left (MarketDataError "eodhd" MarketDataNotConfigured "no key"))
              }
          chain = [yahooProv, unconfiguredEodhd, tdProv]

      -- Call 1 at t0: Yahoo returns 429 -> skips unconfigured EODHD -> falls back to Twelve Data
      r1 <- runProviderChainAt t0 60 tracker chain "AAPL" "6mo" "1d"
      r1 `shouldBe` Right ("twelvedata", sampleBars)
      readIORef yahooCalls `shouldReturn` 1
      readIORef tdCalls `shouldReturn` 1

      -- Call 2 at t0 + 20s (within 45s Retry-After cooldown): skips Yahoo completely -> hits Twelve Data directly
      r2 <- runProviderChainAt (addUTCTime 20 t0) 60 tracker chain "MSFT" "6mo" "1d"
      r2 `shouldBe` Right ("twelvedata", sampleBars)
      readIORef yahooCalls `shouldReturn` 1
      readIORef tdCalls `shouldReturn` 2

      -- Call 3 at t0 + 50s (after 45s cooldown expired): retries Yahoo and succeeds
      r3 <- runProviderChainAt (addUTCTime 50 t0) 60 tracker chain "NVDA" "6mo" "1d"
      r3 `shouldBe` Right ("yahoo", sampleBars)
      readIORef yahooCalls `shouldReturn` 2
      readIORef tdCalls `shouldReturn` 2
