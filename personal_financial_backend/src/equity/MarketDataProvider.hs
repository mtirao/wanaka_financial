-- | Market-data provider abstraction, upstream HTTP 429/5xx/latency telemetry,
-- and cooldown-aware provider fallback chaining.
module MarketDataProvider
  ( MarketDataProviderId (..),
    providerIdText,
    parseProviderOrder,
    MarketDataErrorKind (..),
    MarketDataError (..),
    isTransientError,
    errorReasonTag,
    errorRetryAfter,
    MarketDataEvent (..),
    ProviderStats (..),
    emptyProviderStats,
    MarketDataMetrics,
    newMarketDataMetrics,
    recordMarketDataEvent,
    readMarketDataMetrics,
    formatMarketDataLog,
    MarketDataProvider (..),
    CooldownTracker,
    newCooldownTracker,
    runProviderChain,
    runProviderChainAt,
    parseRetryAfterHeader,
    measureLatencyMs,
  )
where

import qualified Data.ByteString.Char8 as BS8
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef)
import Data.List (nub)
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as Map
import Data.Maybe (fromMaybe, mapMaybe)
import Data.Text (Text)
import qualified Data.Text as T
import Data.Time (UTCTime, addUTCTime, diffUTCTime, getCurrentTime)
import Network.HTTP.Types (Header)
import Text.Read (readMaybe)

import EquityIndicators (OhlcvBar)

data MarketDataProviderId
  = ProviderYahoo
  | ProviderTwelveData
  | ProviderEodhd
  deriving stock (Eq, Ord, Show)

providerIdText :: MarketDataProviderId -> Text
providerIdText = \case
  ProviderYahoo -> "yahoo"
  ProviderTwelveData -> "twelvedata"
  ProviderEodhd -> "eodhd"

-- | Parse @equity.market_data_provider@ / @EQUITY_MARKET_DATA_PROVIDER@ into an
-- ordered fallback chain.
--
--   * @"auto"@ (default): Yahoo -> Twelve Data -> EODHD
--   * @"twelvedata"@: Twelve Data -> Yahoo -> EODHD
--   * @"eodhd"@: EODHD -> Yahoo -> Twelve Data
--   * @"yahoo"@: Yahoo only
--   * Comma-separated list (e.g. @"twelvedata,yahoo"@): exact deduplicated order
parseProviderOrder :: Text -> [MarketDataProviderId]
parseProviderOrder raw =
  case T.toLower (T.strip raw) of
    "" -> [ProviderYahoo, ProviderTwelveData, ProviderEodhd]
    "auto" -> [ProviderYahoo, ProviderTwelveData, ProviderEodhd]
    "yahoo" -> [ProviderYahoo]
    "twelvedata" -> [ProviderTwelveData, ProviderYahoo, ProviderEodhd]
    "twelve_data" -> [ProviderTwelveData, ProviderYahoo, ProviderEodhd]
    "twelve-data" -> [ProviderTwelveData, ProviderYahoo, ProviderEodhd]
    "eodhd" -> [ProviderEodhd, ProviderYahoo, ProviderTwelveData]
    other ->
      let parsed = nub (mapMaybe parseSingle (T.splitOn "," other))
       in if Prelude.null parsed
            then [ProviderYahoo, ProviderTwelveData, ProviderEodhd]
            else parsed
  where
    parseSingle :: Text -> Maybe MarketDataProviderId
    parseSingle s = case T.toLower (T.strip s) of
      "yahoo" -> Just ProviderYahoo
      "twelvedata" -> Just ProviderTwelveData
      "twelve_data" -> Just ProviderTwelveData
      "twelve-data" -> Just ProviderTwelveData
      "eodhd" -> Just ProviderEodhd
      _ -> Nothing

data MarketDataErrorKind
  = MarketDataRateLimited (Maybe Int) -- ^ HTTP 429 (+ optional Retry-After seconds)
  | MarketDataNotFound                -- ^ ticker not found (HTTP 404 or provider not-found)
  | MarketDataUpstreamError Int       -- ^ upstream HTTP 5xx or unexpected non-2xx
  | MarketDataNetworkError            -- ^ timeout / DNS / TLS / connection failure
  | MarketDataParseError              -- ^ malformed JSON or empty bar list
  | MarketDataNotConfigured           -- ^ provider API key not set
  deriving stock (Eq, Show)

data MarketDataError = MarketDataError
  { providerName :: Text,
    errorKind :: MarketDataErrorKind,
    errorMessage :: Text
  }
  deriving stock (Eq, Show)

isTransientError :: MarketDataErrorKind -> Bool
isTransientError = \case
  MarketDataRateLimited _ -> True
  MarketDataUpstreamError code -> code >= 500 || code == 429
  MarketDataNetworkError -> True
  _ -> False

errorReasonTag :: MarketDataErrorKind -> Text
errorReasonTag = \case
  MarketDataRateLimited _ -> "rate_limited"
  MarketDataNotFound -> "not_found"
  MarketDataUpstreamError code
    | code >= 500 -> "upstream_5xx"
    | otherwise -> "upstream_http_" <> T.pack (show code)
  MarketDataNetworkError -> "network_error"
  MarketDataParseError -> "parse_error"
  MarketDataNotConfigured -> "not_configured"

errorRetryAfter :: MarketDataErrorKind -> Maybe Int
errorRetryAfter = \case
  MarketDataRateLimited mSec -> mSec
  _ -> Nothing

-- --------------------------------------------------------------- Telemetry

data MarketDataEvent = MarketDataEvent
  { eventProvider :: Text,
    eventHost :: Text,
    eventTicker :: Text,
    eventStatusCode :: Maybe Int,
    eventLatencyMs :: Int,
    eventOutcome :: Text
  }
  deriving stock (Eq, Show)

data ProviderStats = ProviderStats
  { totalRequests :: Int,
    successCount :: Int,
    rateLimited429Count :: Int,
    server5xxCount :: Int,
    networkErrorCount :: Int,
    otherErrorCount :: Int,
    totalLatencyMs :: Int,
    maxLatencyMs :: Int,
    lastStatusCode :: Maybe Int,
    last429At :: Maybe UTCTime
  }
  deriving stock (Eq, Show)

emptyProviderStats :: ProviderStats
emptyProviderStats =
  ProviderStats
    { totalRequests = 0,
      successCount = 0,
      rateLimited429Count = 0,
      server5xxCount = 0,
      networkErrorCount = 0,
      otherErrorCount = 0,
      totalLatencyMs = 0,
      maxLatencyMs = 0,
      lastStatusCode = Nothing,
      last429At = Nothing
    }

newtype MarketDataMetrics = MarketDataMetrics (IORef (Map Text ProviderStats))

newMarketDataMetrics :: IO MarketDataMetrics
newMarketDataMetrics = MarketDataMetrics <$> newIORef Map.empty

-- | Record an upstream request outcome and return the updated per-provider stats.
recordMarketDataEvent :: UTCTime -> MarketDataMetrics -> MarketDataEvent -> IO ProviderStats
recordMarketDataEvent now (MarketDataMetrics ref) ev =
  atomicModifyIORef' ref $ \m ->
    let prev = Map.findWithDefault emptyProviderStats ev.eventProvider m
        isOk = ev.eventOutcome == "ok"
        is429 = ev.eventOutcome == "rate_limited" || ev.eventStatusCode == Just 429
        is5xx = maybe False (>= 500) ev.eventStatusCode
        isNet = ev.eventOutcome == "network_error"
        next =
          ProviderStats
            { totalRequests = prev.totalRequests + 1,
              successCount = prev.successCount + if isOk then 1 else 0,
              rateLimited429Count = prev.rateLimited429Count + if is429 then 1 else 0,
              server5xxCount = prev.server5xxCount + if is5xx then 1 else 0,
              networkErrorCount = prev.networkErrorCount + if isNet then 1 else 0,
              otherErrorCount =
                prev.otherErrorCount + if not isOk && not is429 && not is5xx && not isNet then 1 else 0,
              totalLatencyMs = prev.totalLatencyMs + max 0 ev.eventLatencyMs,
              maxLatencyMs = max prev.maxLatencyMs (max 0 ev.eventLatencyMs),
              lastStatusCode = ev.eventStatusCode,
              last429At = if is429 then Just now else prev.last429At
            }
     in (Map.insert ev.eventProvider next m, next)

readMarketDataMetrics :: MarketDataMetrics -> IO (Map Text ProviderStats)
readMarketDataMetrics (MarketDataMetrics ref) = readIORef ref

-- | Single-line plain-ASCII log format friendly to Cloud Logging metrics/alerts.
formatMarketDataLog :: MarketDataEvent -> ProviderStats -> Text
formatMarketDataLog ev stats =
  let level =
        if ev.eventOutcome == "ok"
          then "INFO"
          else "WARN"
      statusStr = maybe "none" (T.pack . show) ev.eventStatusCode
   in "[market-data] "
        <> level
        <> " provider="
        <> ev.eventProvider
        <> " host="
        <> ev.eventHost
        <> " ticker="
        <> ev.eventTicker
        <> " status="
        <> statusStr
        <> " latency_ms="
        <> T.pack (show (max 0 ev.eventLatencyMs))
        <> " outcome="
        <> ev.eventOutcome
        <> " total_429="
        <> T.pack (show stats.rateLimited429Count)
        <> " total_5xx="
        <> T.pack (show stats.server5xxCount)

-- ---------------------------------------------------------- Provider Chain

data MarketDataProvider = MarketDataProvider
  { providerId :: MarketDataProviderId,
    providerLabel :: Text,
    fetchBars :: Text -> Text -> Text -> IO (Either MarketDataError [OhlcvBar])
  }

-- | Tracks temporary 429 cooldown expiry timestamps per provider.
newtype CooldownTracker = CooldownTracker (IORef (Map MarketDataProviderId UTCTime))

newCooldownTracker :: IO CooldownTracker
newCooldownTracker = CooldownTracker <$> newIORef Map.empty

runProviderChain ::
  Int ->
  CooldownTracker ->
  [MarketDataProvider] ->
  Text ->
  Text ->
  Text ->
  IO (Either MarketDataError (Text, [OhlcvBar]))
runProviderChain cooldownSecs tracker providers ticker period interval = do
  now <- getCurrentTime
  runProviderChainAt now cooldownSecs tracker providers ticker period interval

-- | Execute @providers@ in order, skipping any provider currently in 429 cooldown.
-- Records a cooldown whenever a provider returns 'MarketDataRateLimited'.
runProviderChainAt ::
  UTCTime ->
  Int ->
  CooldownTracker ->
  [MarketDataProvider] ->
  Text ->
  Text ->
  Text ->
  IO (Either MarketDataError (Text, [OhlcvBar]))
runProviderChainAt now cooldownSecs (CooldownTracker ref) providers ticker period interval = do
  cooldowns <- readIORef ref
  let isCooled :: MarketDataProvider -> Bool
      isCooled p = maybe False (> now) (Map.lookup p.providerId cooldowns)
      active = Prelude.filter (not . isCooled) providers
      cooledErrs =
        [ let remSecs = max 1 (ceiling (diffUTCTime untilT now))
           in MarketDataError
                { providerName = p.providerLabel,
                  errorKind = MarketDataRateLimited (Just remSecs),
                  errorMessage = p.providerLabel <> " is temporarily cooling down after HTTP 429."
                }
        | p <- providers,
          Just untilT <- [Map.lookup p.providerId cooldowns],
          untilT > now
        ]
  go cooledErrs active
  where
    go :: [MarketDataError] -> [MarketDataProvider] -> IO (Either MarketDataError (Text, [OhlcvBar]))
    go errs [] =
      pure (Left (pickBestError ticker errs))
    go errs (p : rest) = do
      res <- p.fetchBars ticker period interval
      case res of
        Right bars@(_ : _) ->
          pure (Right (p.providerLabel, bars))
        Right [] ->
          let emptyErr =
                MarketDataError
                  { providerName = p.providerLabel,
                    errorKind = MarketDataParseError,
                    errorMessage = p.providerLabel <> " returned an empty bar series."
                  }
           in go (errs ++ [emptyErr]) rest
        Left err -> do
          case err.errorKind of
            MarketDataRateLimited mRetry | cooldownSecs > 0 -> do
              let dur = Prelude.min 300 (Prelude.max 1 (fromMaybe cooldownSecs mRetry))
                  untilT = addUTCTime (fromIntegral dur) now
              atomicModifyIORef' ref (\m -> (Map.insert p.providerId untilT m, ()))
            _ -> pure ()
          go (errs ++ [err]) rest

pickBestError :: Text -> [MarketDataError] -> MarketDataError
pickBestError ticker [] =
  MarketDataError
    { providerName = "market-data",
      errorKind = MarketDataNotFound,
      errorMessage = "No market-data providers configured for " <> ticker <> "."
    }
pickBestError _ errs =
  Prelude.foldr1 choose errs
  where
    choose :: MarketDataError -> MarketDataError -> MarketDataError
    choose a b
      | priority a.errorKind >= priority b.errorKind = a
      | otherwise = b

    priority :: MarketDataErrorKind -> Int
    priority = \case
      MarketDataRateLimited _ -> 5
      MarketDataUpstreamError c | c >= 500 -> 4
      MarketDataNetworkError -> 4
      MarketDataUpstreamError _ -> 3
      MarketDataParseError -> 2
      MarketDataNotFound -> 1
      MarketDataNotConfigured -> 0

-- ----------------------------------------------------------------- Helpers

parseRetryAfterHeader :: [Header] -> Maybe Int
parseRetryAfterHeader hdrs = do
  raw <- lookup "Retry-After" hdrs
  let trimmed = Prelude.dropWhile (== ' ') (BS8.unpack raw)
  n <- readMaybe trimmed :: Maybe Int
  if n > 0 then Just n else Nothing

measureLatencyMs :: UTCTime -> UTCTime -> Int
measureLatencyMs start end =
  max 0 (round (diffUTCTime end start * 1000))
