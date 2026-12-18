module FxServiceSpec (spec) where

import qualified Data.ByteString.Lazy.Char8 as BL8
import Data.IORef (atomicModifyIORef', newIORef, readIORef, writeIORef)
import qualified Data.Map.Strict as Map
import Data.Time (Day, UTCTime (..), addUTCTime, fromGregorian)
import Test.Hspec

import Fx (FxHistory (..), FxSnapshot (..), fallbackSource, lookupFxOn, rebaseSnapshot, sampleSource, sanitizePerUsdRates)
import FxClient
  ( FxProvider (..),
    currencyApiHistoricalUrl,
    frankfurterHistoricalUrl,
    historicalProviderUrls,
    parseAnyFxPayload,
    parseCurrencyApi,
    parseExchangeRateApi,
    parseFrankfurterApi,
    parseFxProvider,
  )
import FxDTO (FxRates (..))
import FxService (FxConfig (..), backfillDateRange, defaultFxConfig, getFxHistory, getFxRates, newFullStubFxEnv, newStubFxEnv)

approx :: Double -> Double -> Bool
approx expected actual = abs (expected - actual) < 1e-9

spec :: Spec
spec = describe "Dynamic FX (FxClient & FxService)" $ do
  let today = fromGregorian 2026 12 18
      t0 = UTCTime today 36000

  describe "sanitizePerUsdRates and rebaseSnapshot" $ do
    it "uppercases valid ISO-3 codes, drops invalid keys/rates, and ensures USD = 1.0" $ do
      let raw =
            Map.fromList
              [ ("eur", 0.93),
                (" ars ", 1617.5),
                ("usdt", 1.0),
                ("1inch", 2.5),
                ("BAD", 0.0),
                ("NEG", -1.5),
                ("INF", 1 / 0),
                ("NAN", 0 / 0)
              ]
          cleaned = sanitizePerUsdRates raw
      Map.keys cleaned `shouldBe` ["ARS", "EUR", "USD"]
      Map.lookup "USD" cleaned `shouldBe` Just 1.0
      Map.lookup "EUR" cleaned `shouldBe` Just 0.93
      Map.lookup "ARS" cleaned `shouldBe` Just 1617.5

    it "sets rates[base] to exactly 1.0 when re-basing a snapshot" $ do
      let snap = FxSnapshot today "Live" (Map.fromList [("USD", 1.0), ("EUR", 0.93337), ("ARS", 1617.6793)])
          eurFx = rebaseSnapshot "EUR" snap
      eurFx.base `shouldBe` "EUR"
      eurFx.asOf `shouldBe` today
      eurFx.source `shouldBe` "Live"
      Map.lookup "EUR" eurFx.rates `shouldBe` Just 1.0
      Map.lookup "USD" eurFx.rates `shouldSatisfy` maybe False (approx (1.0 / 0.93337))
      Map.lookup "ARS" eurFx.rates `shouldSatisfy` maybe False (approx (1617.6793 / 0.93337))

  describe "parseFxProvider" $ do
    it "resolves named providers and custom URL overrides" $ do
      parseFxProvider "auto" Nothing `shouldBe` FxProviderAuto
      parseFxProvider "exchangerate-api" Nothing `shouldBe` FxProviderExchangeRate
      parseFxProvider "CURRENCY-API" Nothing `shouldBe` FxProviderCurrencyApi
      parseFxProvider "frankfurter" Nothing `shouldBe` FxProviderFrankfurter
      parseFxProvider "static" Nothing `shouldBe` FxProviderStatic
      parseFxProvider "auto" (Just "https://fx.internal/latest") `shouldBe` FxProviderCustom "https://fx.internal/latest"
      parseFxProvider "custom" (Just "  https://fx.internal/latest  ") `shouldBe` FxProviderCustom "https://fx.internal/latest"
      parseFxProvider "custom" (Just "   ") `shouldBe` FxProviderAuto

  describe "provider JSON parsers" $ do
    it "parses open ExchangeRate-API payloads with unix update timestamp" $ do
      let body =
            BL8.pack
              "{\"result\":\"success\",\"time_last_update_unix\":1797552151,\"base_code\":\"USD\",\"rates\":{\"USD\":1,\"EUR\":0.93337,\"ARS\":1617.6793}}"
      case parseExchangeRateApi (fromGregorian 2026 1 1) body of
        Left err -> expectationFailure ("unexpected error: " <> show err)
        Right snap -> do
          snap.asOf `shouldBe` fromGregorian 2026 12 18
          snap.source `shouldBe` "ExchangeRate-API"
          Map.lookup "EUR" snap.perUsdRates `shouldBe` Just 0.93337
          Map.lookup "ARS" snap.perUsdRates `shouldBe` Just 1617.6793

    it "parses paid ExchangeRate-API conversion_rates payloads and rejects API errors" $ do
      let okBody =
            BL8.pack
              "{\"result\":\"success\",\"base_code\":\"USD\",\"conversion_rates\":{\"USD\":1,\"GBP\":0.78}}"
          errBody =
            BL8.pack
              "{\"result\":\"error\",\"error-type\":\"invalid-key\"}"
      case parseExchangeRateApi today okBody of
        Left err -> expectationFailure ("unexpected error: " <> show err)
        Right snap -> Map.lookup "GBP" snap.perUsdRates `shouldBe` Just 0.78
      parseExchangeRateApi today errBody `shouldSatisfy` isLeft

    it "parses Fawaz Currency API payloads and filters non-ISO3 keys" $ do
      let body =
            BL8.pack
              "{\"date\":\"2026-12-17\",\"usd\":{\"eur\":0.94,\"ars\":1620.5,\"usdt\":1.0,\"1inch\":3.1}}"
      case parseCurrencyApi today "Currency API (jsDelivr)" body of
        Left err -> expectationFailure ("unexpected error: " <> show err)
        Right snap -> do
          snap.asOf `shouldBe` fromGregorian 2026 12 17
          snap.source `shouldBe` "Currency API (jsDelivr)"
          Map.keys snap.perUsdRates `shouldBe` ["ARS", "EUR", "USD"]
          Map.lookup "ARS" snap.perUsdRates `shouldBe` Just 1620.5

    it "parses Frankfurter/ECB payloads and inserts USD = 1.0" $ do
      let body =
            BL8.pack
              "{\"amount\":1.0,\"base\":\"USD\",\"date\":\"2026-12-17\",\"rates\":{\"EUR\":0.93,\"JPY\":161.2}}"
      case parseFrankfurterApi today body of
        Left err -> expectationFailure ("unexpected error: " <> show err)
        Right snap -> do
          snap.asOf `shouldBe` fromGregorian 2026 12 17
          snap.source `shouldBe` "ECB (Frankfurter)"
          Map.lookup "USD" snap.perUsdRates `shouldBe` Just 1.0
          Map.lookup "EUR" snap.perUsdRates `shouldBe` Just 0.93
          Map.lookup "JPY" snap.perUsdRates `shouldBe` Just 161.2

    it "auto-detects ExchangeRate-API, Currency API, and Frankfurter payloads in parseAnyFxPayload" $ do
      let erBody = BL8.pack "{\"result\":\"success\",\"base_code\":\"USD\",\"rates\":{\"USD\":1,\"EUR\":0.91}}"
          caBody = BL8.pack "{\"date\":\"2026-12-18\",\"usd\":{\"eur\":0.92,\"brl\":5.7}}"
          ffBody = BL8.pack "{\"base\":\"USD\",\"date\":\"2026-12-18\",\"rates\":{\"EUR\":0.93}}"
      parseAnyFxPayload today "Custom" erBody `shouldSatisfy` isRight
      parseAnyFxPayload today "Custom" caBody `shouldSatisfy` isRight
      parseAnyFxPayload today "Custom" ffBody `shouldSatisfy` isRight

  describe "FxService.getFxRates caching and fallback" $ do
    it "fetches once, serves multiple base currencies from cache within TTL, and refreshes after expiry" $ do
      clockRef <- newIORef t0
      callsRef <- newIORef (0 :: Int)
      let snap1 = FxSnapshot today "ExchangeRate-API" (Map.fromList [("USD", 1.0), ("EUR", 0.90), ("ARS", 1600.0)])
          snap2 = FxSnapshot today "ExchangeRate-API" (Map.fromList [("USD", 1.0), ("EUR", 0.95), ("ARS", 1650.0)])
          fetchFn = do
            n <- atomicModifyIORef' callsRef (\c -> (c + 1, c + 1))
            pure (Right (if n == 1 then snap1 else snap2))
          cfg = defaultFxConfig {cacheTtlSeconds = 3600}
      env <- newStubFxEnv cfg fetchFn (readIORef clockRef)

      fxUsd <- getFxRates env "USD"
      fxEur <- getFxRates env "EUR"
      fxArs <- getFxRates env "ARS"
      readIORef callsRef `shouldReturn` 1
      fxUsd.source `shouldBe` "ExchangeRate-API"
      Map.lookup "EUR" fxUsd.rates `shouldBe` Just 0.90
      Map.lookup "USD" fxEur.rates `shouldSatisfy` maybe False (approx (1.0 / 0.90))
      Map.lookup "USD" fxArs.rates `shouldSatisfy` maybe False (approx (1.0 / 1600.0))

      -- Advance past TTL: triggers a single refresh
      writeIORef clockRef (addUTCTime 3601 t0)
      fxUsd2 <- getFxRates env "USD"
      readIORef callsRef `shouldReturn` 2
      Map.lookup "EUR" fxUsd2.rates `shouldBe` Just 0.95

    it "serves stale cached rates with backoff on refresh failure and recovers when upstream returns" $ do
      clockRef <- newIORef t0
      callsRef <- newIORef (0 :: Int)
      let snap1 = FxSnapshot today "ExchangeRate-API" (Map.fromList [("USD", 1.0), ("EUR", 0.91)])
          snap3 = FxSnapshot today "ExchangeRate-API" (Map.fromList [("USD", 1.0), ("EUR", 0.94)])
          fetchFn = do
            n <- atomicModifyIORef' callsRef (\c -> (c + 1, c + 1))
            pure $ case n of
              1 -> Right snap1
              2 -> Left "upstream 503"
              _ -> Right snap3
          cfg = defaultFxConfig {cacheTtlSeconds = 300, retryBackoffSeconds = 60}
      env <- newStubFxEnv cfg fetchFn (readIORef clockRef)

      _ <- getFxRates env "USD"
      readIORef callsRef `shouldReturn` 1

      -- Expire TTL while upstream is down -> serves stale cache with "(cached)"
      writeIORef clockRef (addUTCTime 301 t0)
      stale1 <- getFxRates env "USD"
      stale1.source `shouldBe` "ExchangeRate-API (cached)"
      Map.lookup "EUR" stale1.rates `shouldBe` Just 0.91
      readIORef callsRef `shouldReturn` 2

      -- Within retry backoff window -> does NOT hammer upstream
      writeIORef clockRef (addUTCTime 330 t0)
      stale2 <- getFxRates env "USD"
      stale2.source `shouldBe` "ExchangeRate-API (cached)"
      readIORef callsRef `shouldReturn` 2

      -- Past retry backoff -> recovers with fresh rates
      writeIORef clockRef (addUTCTime 362 t0)
      recovered <- getFxRates env "USD"
      recovered.source `shouldBe` "ExchangeRate-API"
      Map.lookup "EUR" recovered.rates `shouldBe` Just 0.94
      readIORef callsRef `shouldReturn` 3

    it "falls back to offline sample rates on cold-start error and recovers after backoff" $ do
      clockRef <- newIORef t0
      callsRef <- newIORef (0 :: Int)
      let liveSnap = FxSnapshot today "ExchangeRate-API" (Map.fromList [("USD", 1.0), ("EUR", 0.89)])
          fetchFn = do
            n <- atomicModifyIORef' callsRef (\c -> (c + 1, c + 1))
            pure (if n == 1 then Left "no internet" else Right liveSnap)
          cfg = defaultFxConfig {cacheTtlSeconds = 300, retryBackoffSeconds = 60}
      env <- newStubFxEnv cfg fetchFn (readIORef clockRef)

      fb <- getFxRates env "USD"
      fb.source `shouldBe` fallbackSource
      Map.lookup "EUR" fb.rates `shouldBe` Just 0.92
      readIORef callsRef `shouldReturn` 1

      -- Still in backoff window
      writeIORef clockRef (addUTCTime 30 t0)
      _ <- getFxRates env "USD"
      readIORef callsRef `shouldReturn` 1

      -- After backoff, live provider succeeds
      writeIORef clockRef (addUTCTime 61 t0)
      live <- getFxRates env "USD"
      live.source `shouldBe` "ExchangeRate-API"
      Map.lookup "EUR" live.rates `shouldBe` Just 0.89
      readIORef callsRef `shouldReturn` 2

    it "never performs outbound fetches when configured in static mode" $ do
      callsRef <- newIORef (0 :: Int)
      let fetchFn = do
            _ <- atomicModifyIORef' callsRef (\c -> (c + 1, ()))
            pure (Left "should not be called")
          cfg = defaultFxConfig {fxProvider = FxProviderStatic}
      env <- newStubFxEnv cfg fetchFn (pure t0)

      fx <- getFxRates env "USD"
      fx.source `shouldBe` sampleSource
      Map.size fx.rates `shouldBe` 10
      readIORef callsRef `shouldReturn` 0

  describe "Historical URLs, DB persistence, fallback, and bounded backfill" $ do
    it "builds YYYY-MM-DD historical URLs for Currency API and Frankfurter" $ do
      let d = fromGregorian 2025 3 9
      currencyApiHistoricalUrl d
        `shouldBe` "https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@2025-03-09/v1/currencies/usd.json"
      frankfurterHistoricalUrl d
        `shouldBe` "https://api.frankfurter.dev/v1/2025-03-09?base=USD"
      -- ExchangeRate-API and custom latest-rate URLs fall back to Currency API + Frankfurter for historical dates;
      -- only static mode stays offline.
      length (historicalProviderUrls FxProviderExchangeRate d) `shouldBe` 3
      length (historicalProviderUrls (FxProviderCustom "https://v6.exchangerate-api.com/v6/key/latest/USD") d) `shouldBe` 3
      historicalProviderUrls FxProviderStatic d `shouldBe` []

    it "warms cold cache from fresh DB snapshot and falls back to persisted DB snapshot before offline sample rates" $ do
      let dbDay = fromGregorian 2026 12 17
          dbSnap = FxSnapshot dbDay "ExchangeRate-API" (Map.fromList [("USD", 1.0), ("EUR", 0.91)])
      callsRef <- newIORef (0 :: Int)
      let fetchFn = do
            _ <- atomicModifyIORef' callsRef (\c -> (c + 1, ()))
            pure (Left "upstream down")
          -- Fresh DB snapshot (fetched 100s ago, within 3600s TTL): warms cache with 0 upstream calls
          freshDbFn = pure (Right (Just (dbSnap, addUTCTime (-100) t0)))
      envFresh <-
        newFullStubFxEnv
          defaultFxConfig {cacheTtlSeconds = 3600}
          fetchFn
          (\_ -> pure (Left "unused"))
          (\_ _ -> pure (Right ()))
          freshDbFn
          (\_ -> pure (Right [dbSnap]))
          (\_ _ -> pure (Right [dbDay]))
          (pure t0)

      warmed <- getFxRates envFresh "USD"
      warmed.source `shouldBe` "ExchangeRate-API"
      Map.lookup "EUR" warmed.rates `shouldBe` Just 0.91
      readIORef callsRef `shouldReturn` 0

      -- Stale DB snapshot (fetched 2 days ago) + upstream down -> serves DB snapshot with "(cached)", not hardcoded 0.92
      let staleDbFn = pure (Right (Just (dbSnap, addUTCTime (-172800) t0)))
      envFallback <-
        newFullStubFxEnv
          defaultFxConfig {cacheTtlSeconds = 3600}
          fetchFn
          (\_ -> pure (Left "unused"))
          (\_ _ -> pure (Right ()))
          staleDbFn
          (\_ -> pure (Right [dbSnap]))
          (\_ _ -> pure (Right [dbDay]))
          (pure t0)

      fb <- getFxRates envFallback "USD"
      fb.source `shouldBe` "ExchangeRate-API (cached)"
      Map.lookup "EUR" fb.rates `shouldBe` Just 0.91
      readIORef callsRef `shouldReturn` 1

    it "persists live fetches, backfills missing past dates up to the cap, and caches missing dates" $ do
      let d1 = fromGregorian 2026 1 10
          d2 = fromGregorian 2026 2 10
          d3 = fromGregorian 2026 3 10
          liveToday = FxSnapshot today "ExchangeRate-API" (Map.fromList [("USD", 1.0), ("EUR", 0.95)])
      dbStore <- newIORef (Map.empty :: Map.Map Day FxSnapshot)
      histCalls <- newIORef ([] :: [Day])
      let persistFn snap _ = do
            atomicModifyIORef' dbStore (\m -> (Map.insert snap.asOf snap m, ()))
            pure (Right ())
          loadHistFn maxD = do
            m <- readIORef dbStore
            pure (Right [s | (d, s) <- Map.toAscList m, d <= maxD])
          loadDaysFn f t = do
            m <- readIORef dbStore
            pure (Right [d | d <- Map.keys m, d >= f && d <= t])
          fetchHistFn d = do
            atomicModifyIORef' histCalls (\xs -> (d : xs, ()))
            pure $
              if d == d1
                then Right (FxSnapshot d1 "Currency API (jsDelivr)" (Map.fromList [("USD", 1.0), ("EUR", 0.80)]))
                else Left "not available"
          cfg = defaultFxConfig {historicalBackfill = True, maxBackfillPerRequest = 2}
      env <-
        newFullStubFxEnv
          cfg
          (pure (Right liveToday))
          fetchHistFn
          persistFn
          (pure (Right Nothing))
          loadHistFn
          loadDaysFn
          (pure t0)

      hist1 <- getFxHistory env "USD" [d1, d2, d3]
      -- Only up to maxBackfillPerRequest (2) missing dates fetched on first call (d1 and d2)
      calls1 <- readIORef histCalls
      length calls1 `shouldBe` 2
      Map.lookup "EUR" (lookupFxOn hist1 d1).rates `shouldBe` Just 0.80
      Map.lookup "EUR" hist1.currentRates.rates `shouldBe` Just 0.95

      -- Second call: d1 is now in DB, d2 is in negative cache -> only d3 is attempted
      _ <- getFxHistory env "USD" [d1, d2, d3]
      calls2 <- readIORef histCalls
      length calls2 `shouldBe` 3

      -- Bulk backfill skips already-persisted d1
      (fetched, skipped, failed) <- backfillDateRange env d1 (fromGregorian 2026 1 11)
      fetched `shouldBe` 0
      skipped `shouldBe` 1
      failed `shouldBe` 1

isLeft :: Either a b -> Bool
isLeft (Left _) = True
isLeft (Right _) = False

isRight :: Either a b -> Bool
isRight (Right _) = True
isRight (Left _) = False
