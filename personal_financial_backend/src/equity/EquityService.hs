-- | Orchestrates equity market data fetching (via chained providers with 429
-- telemetry and cooldowns), indicator/signal computation, optional Claude AI
-- enrichment, per-user hourly/daily AI quotas, single-flight request coalescing,
-- stale-cache graceful degradation, and bounded concurrency.
module EquityService
  ( EquityConfig (..),
    defaultEquityConfig,
    AiQuotaExceeded (..),
    EquityServiceError (..),
    staleMarketDataNotice,
    EquityEnv (..),
    newEquityEnv,
    newStubEquityEnv,
    newStubEquityEnvWithClock,
    newStubEquityEnvWithRichFetch,
    analyzeTickers,
    analyzeTickersForUser,
  )
where

import Data.List (nub)
import Data.Maybe (isNothing)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.IO as TIO
import Data.Time (UTCTime, getCurrentTime)
import Network.HTTP.Client (Manager)
import System.Environment (lookupEnv)
import System.IO (stderr)

import AnthropicClient (generateAiSummary)
import EodhdClient (eodhdProvider)
import EquityCache
  ( CacheLookupResult (..),
    SingleFlight,
    TtlCache,
    cacheInsertAt,
    cacheInsertWithStaleAt,
    cacheLookupAt,
    cacheLookupWithStaleAt,
    mapConcurrentlyBounded,
    newSingleFlight,
    newTtlCache,
    singleFlight,
  )
import EquityIndicators (IndicatorConfig, IndicatorSnapshot (..), OhlcvBar, computeIndicators, defaultIndicatorConfig)
import EquityInsightDTO (EquityInsightDTO (..), toInsightDTO)
import EquitySignals (EquitySignal, SignalConfig, SignalEvaluation (..), computeSignal, defaultSignalConfig)
import MarketDataProvider
  ( CooldownTracker,
    MarketDataError (..),
    MarketDataErrorKind (..),
    MarketDataMetrics,
    MarketDataProvider,
    MarketDataProviderId (..),
    errorReasonTag,
    errorRetryAfter,
    isTransientError,
    newCooldownTracker,
    newMarketDataMetrics,
    runProviderChainAt,
  )
import RateLimiter
  ( RateLimitDecision (..),
    RateLimitRule (..),
    RateLimiter,
    checkMultiWindowCountAt,
    newRateLimiter,
  )
import TwelveDataClient (twelveDataProvider)
import YahooFinanceClient (yahooMarketDataProvider)

data EquityConfig = EquityConfig
  { fetchPeriod :: Text,
    fetchInterval :: Text,
    cacheTtlSeconds :: Int,
    staleCacheTtlSeconds :: Int,
    maxCacheEntries :: Int,
    maxConcurrency :: Int,
    aiEnabled :: Bool,
    aiModel :: Text,
    aiApiKeyEnv :: Text,
    aiQuotaHourly :: Int,
    aiQuotaDaily :: Int,
    marketDataProviders :: [MarketDataProviderId],
    twelveDataApiKeyEnv :: Text,
    eodhdApiKeyEnv :: Text,
    provider429CooldownSeconds :: Int,
    indicatorConfig :: IndicatorConfig,
    signalConfig :: SignalConfig
  }
  deriving stock (Eq, Show)

defaultEquityConfig :: EquityConfig
defaultEquityConfig =
  EquityConfig
    { fetchPeriod = "6mo",
      fetchInterval = "1d",
      cacheTtlSeconds = 1800, -- 30 minutes
      staleCacheTtlSeconds = 86400, -- 24 hours stale fallback grace
      maxCacheEntries = 500,
      maxConcurrency = 4,
      aiEnabled = True,
      aiModel = "claude-sonnet-5-5",
      aiApiKeyEnv = "ANTHROPIC_API_KEY",
      aiQuotaHourly = 15,
      aiQuotaDaily = 50,
      marketDataProviders = [ProviderYahoo, ProviderTwelveData, ProviderEodhd],
      twelveDataApiKeyEnv = "TWELVEDATA_API_KEY",
      eodhdApiKeyEnv = "EODHD_API_KEY",
      provider429CooldownSeconds = 60,
      indicatorConfig = defaultIndicatorConfig,
      signalConfig = defaultSignalConfig
    }

data AiQuotaExceeded = AiQuotaExceeded
  { retryAfterSeconds :: Int,
    hourlyLimit :: Int,
    dailyLimit :: Int
  }
  deriving stock (Eq, Show)

data EquityServiceError
  = EquityQuotaError AiQuotaExceeded
  | EquityMarketDataUnavailable (Maybe Int) Text
  deriving stock (Eq, Show)

staleMarketDataNotice :: Text
staleMarketDataNotice =
  "Showing cached market data (live market data providers are temporarily unavailable)."

type BarsKey = (Text, Text, Text)

type AiKey = (Text, Text, EquitySignal, Int, Int)

data EquityEnv = EquityEnv
  { equityConfig :: EquityConfig,
    barsCache :: TtlCache BarsKey [OhlcvBar],
    aiCache :: TtlCache AiKey Text,
    barsFlight :: SingleFlight BarsKey (Either MarketDataError [OhlcvBar]),
    aiFlight :: SingleFlight AiKey (Either Text (Maybe Text)),
    aiQuotaLimiter :: RateLimiter,
    marketDataMetrics :: MarketDataMetrics,
    cooldownTracker :: CooldownTracker,
    nowFn :: IO UTCTime,
    fetchBarsRichFn :: Text -> Text -> Text -> IO (Either MarketDataError [OhlcvBar]),
    generateAiFn :: Text -> Text -> SignalEvaluation -> IO (Either Text (Maybe Text)),
    lookupApiKeyFn :: Text -> IO (Maybe Text)
  }

-- | Live environment backed by the configured market-data provider chain
-- (Yahoo Finance, Twelve Data, EODHD) and Anthropic over a shared TLS Manager.
newEquityEnv :: Manager -> EquityConfig -> IO EquityEnv
newEquityEnv manager cfg = do
  bCache <- newTtlCache
  aCache <- newTtlCache
  bFlight <- newSingleFlight
  aFlight <- newSingleFlight
  quotaLim <- newRateLimiter
  metrics <- newMarketDataMetrics
  tracker <- newCooldownTracker
  let logFn = TIO.hPutStrLn stderr
      providers = buildProviders manager cfg metrics logFn
      fetchChain ticker period interval = do
        now <- getCurrentTime
        fmap snd <$> runProviderChainAt now cfg.provider429CooldownSeconds tracker providers ticker period interval
  pure
    EquityEnv
      { equityConfig = cfg,
        barsCache = bCache,
        aiCache = aCache,
        barsFlight = bFlight,
        aiFlight = aFlight,
        aiQuotaLimiter = quotaLim,
        marketDataMetrics = metrics,
        cooldownTracker = tracker,
        nowFn = getCurrentTime,
        fetchBarsRichFn = fetchChain,
        generateAiFn = generateAiSummary manager,
        lookupApiKeyFn = lookupNonEmptyEnvText
      }

buildProviders :: Manager -> EquityConfig -> MarketDataMetrics -> (Text -> IO ()) -> [MarketDataProvider]
buildProviders manager cfg metrics logFn = map mk cfg.marketDataProviders
  where
    mk ProviderYahoo = yahooMarketDataProvider manager metrics logFn
    mk ProviderTwelveData = twelveDataProvider manager metrics logFn (lookupNonEmptyEnvText cfg.twelveDataApiKeyEnv)
    mk ProviderEodhd = eodhdProvider manager metrics logFn (lookupNonEmptyEnvText cfg.eodhdApiKeyEnv)

-- | Deterministic environment for unit/WAI tests (no outbound network calls).
newStubEquityEnv ::
  EquityConfig ->
  (Text -> Text -> Text -> IO (Either Text [OhlcvBar])) ->
  (Text -> Text -> SignalEvaluation -> IO (Either Text (Maybe Text))) ->
  (Text -> IO (Maybe Text)) ->
  IO EquityEnv
newStubEquityEnv cfg fetchFn aiFn keyFn =
  newStubEquityEnvWithClock cfg fetchFn aiFn keyFn getCurrentTime

newStubEquityEnvWithClock ::
  EquityConfig ->
  (Text -> Text -> Text -> IO (Either Text [OhlcvBar])) ->
  (Text -> Text -> SignalEvaluation -> IO (Either Text (Maybe Text))) ->
  (Text -> IO (Maybe Text)) ->
  IO UTCTime ->
  IO EquityEnv
newStubEquityEnvWithClock cfg fetchFn aiFn keyFn clock =
  newStubEquityEnvWithRichFetch
    cfg
    (\t p i -> either (\msg -> Left (MarketDataError "stub" MarketDataNotFound msg)) Right <$> fetchFn t p i)
    aiFn
    keyFn
    clock

newStubEquityEnvWithRichFetch ::
  EquityConfig ->
  (Text -> Text -> Text -> IO (Either MarketDataError [OhlcvBar])) ->
  (Text -> Text -> SignalEvaluation -> IO (Either Text (Maybe Text))) ->
  (Text -> IO (Maybe Text)) ->
  IO UTCTime ->
  IO EquityEnv
newStubEquityEnvWithRichFetch cfg fetchRichFn aiFn keyFn clock = do
  bCache <- newTtlCache
  aCache <- newTtlCache
  bFlight <- newSingleFlight
  aFlight <- newSingleFlight
  quotaLim <- newRateLimiter
  metrics <- newMarketDataMetrics
  tracker <- newCooldownTracker
  pure
    EquityEnv
      { equityConfig = cfg,
        barsCache = bCache,
        aiCache = aCache,
        barsFlight = bFlight,
        aiFlight = aFlight,
        aiQuotaLimiter = quotaLim,
        marketDataMetrics = metrics,
        cooldownTracker = tracker,
        nowFn = clock,
        fetchBarsRichFn = fetchRichFn,
        generateAiFn = aiFn,
        lookupApiKeyFn = keyFn
      }

data EvalOutcome
  = EvalOk SignalEvaluation Bool -- ^ Bool = True when served from stale cache fallback
  | EvalTransientFail MarketDataError
  | EvalNotFound

-- | Analyze one or more tickers with single-flight coalescing, bounded concurrency,
-- stale-cache fallback, and in-memory TTL caching (no per-user AI quota check).
analyzeTickers :: EquityEnv -> Bool -> [Text] -> IO [EquityInsightDTO]
analyzeTickers env wantAi tickers = do
  let cfg = env.equityConfig
  outcomes <- mapConcurrentlyBounded cfg.maxConcurrency (evaluateOne env) tickers
  let evalPairs = [(ev, isStale) | EvalOk ev isStale <- outcomes]
  if not wantAi || null evalPairs
    then pure (map (\(ev, isStale) -> applyStaleNote isStale (toInsightDTO ev Nothing Nothing)) evalPairs)
    else enrichWithAi env evalPairs

-- | Analyze one or more tickers for @userId@, enforcing per-user hourly and daily
-- AI quotas on uncached Claude generations and distinguishing temporary upstream
-- unavailability (@EquityMarketDataUnavailable@) from unknown tickers.
analyzeTickersForUser ::
  EquityEnv ->
  Text ->
  Bool ->
  [Text] ->
  IO (Either EquityServiceError [EquityInsightDTO])
analyzeTickersForUser env userId wantAi tickers = do
  let cfg = env.equityConfig
  outcomes <- mapConcurrentlyBounded cfg.maxConcurrency (evaluateOne env) tickers
  let evalPairs = [(ev, isStale) | EvalOk ev isStale <- outcomes]
      transientErrs = [err | EvalTransientFail err <- outcomes]
  case (evalPairs, transientErrs) of
    ([], err : _) ->
      pure $
        Left
          ( EquityMarketDataUnavailable
              (errorRetryAfter err.errorKind)
              (errorReasonTag err.errorKind)
          )
    ([], []) ->
      pure (Right [])
    _ ->
      if not wantAi
        then pure (Right (map (\(ev, isStale) -> applyStaleNote isStale (toInsightDTO ev Nothing Nothing)) evalPairs))
        else
          if not cfg.aiEnabled
            then
              let note = Just "AI summaries are disabled in configuration (equity.ai_enabled = false)."
               in pure (Right (map (\(ev, isStale) -> applyStaleNote isStale (toInsightDTO ev Nothing note)) evalPairs))
            else do
              mKey <- env.lookupApiKeyFn cfg.aiApiKeyEnv
              case mKey of
                Nothing ->
                  let note = Just ("AI summary skipped: environment variable " <> cfg.aiApiKeyEnv <> " is not set.")
                   in pure (Right (map (\(ev, isStale) -> applyStaleNote isStale (toInsightDTO ev Nothing note)) evalPairs))
                Just apiKey -> do
                  now <- env.nowFn
                  let uniqueKeys = nub (map (mkAiKey cfg . fst) evalPairs)
                  cacheResults <- traverse (\k -> cacheLookupAt now k env.aiCache) uniqueKeys
                  let uncachedCount = length (filter isNothing cacheResults)
                      quotaRules =
                        [ RateLimitRule cfg.aiQuotaHourly 3600,
                          RateLimitRule cfg.aiQuotaDaily 86400
                        ]
                  decision <-
                    if uncachedCount <= 0
                      then pure (RateLimitAllowed maxBound)
                      else checkMultiWindowCountAt now env.aiQuotaLimiter ("equity-ai:" <> userId) quotaRules uncachedCount
                  case decision of
                    RateLimitExceeded retrySecs ->
                      pure $
                        Left $
                          EquityQuotaError
                            AiQuotaExceeded
                              { retryAfterSeconds = retrySecs,
                                hourlyLimit = cfg.aiQuotaHourly,
                                dailyLimit = cfg.aiQuotaDaily
                              }
                    RateLimitAllowed _ ->
                      Right <$> mapConcurrentlyBounded cfg.maxConcurrency (enrichPair env apiKey) evalPairs

evaluateOne :: EquityEnv -> Text -> IO EvalOutcome
evaluateOne env ticker = do
  let cfg = env.equityConfig
      cacheKey = (ticker, cfg.fetchPeriod, cfg.fetchInterval)
      staleGrace = fromIntegral (max 0 cfg.staleCacheTtlSeconds)
  now <- env.nowFn
  cached <- cacheLookupWithStaleAt now staleGrace cacheKey env.barsCache
  case cached of
    CacheFresh bars -> pure (toEvalOutcome False bars)
    CacheStale staleBars -> fetchOrFallback cacheKey staleGrace (Just staleBars)
    CacheMiss -> fetchOrFallback cacheKey staleGrace Nothing
  where
    cfg = env.equityConfig

    fetchOrFallback cacheKey staleGrace mStale = do
      res <-
        singleFlight env.barsFlight cacheKey $ do
          now' <- env.nowFn
          cached2 <- cacheLookupWithStaleAt now' staleGrace cacheKey env.barsCache
          case cached2 of
            CacheFresh bars -> pure (Right bars)
            _ -> do
              fetched <- env.fetchBarsRichFn ticker cfg.fetchPeriod cfg.fetchInterval
              case fetched of
                Right bars@(_ : _) -> do
                  nowDone <- env.nowFn
                  cacheInsertWithStaleAt
                    nowDone
                    (fromIntegral cfg.cacheTtlSeconds)
                    staleGrace
                    cfg.maxCacheEntries
                    cacheKey
                    bars
                    env.barsCache
                  pure (Right bars)
                Right [] ->
                  pure (Left (MarketDataError "market-data" MarketDataNotFound "Empty bar series."))
                Left err -> pure (Left err)
      pure $ case res of
        Right bars -> toEvalOutcome False bars
        Left err
          | isTransientError err.errorKind ->
              case mStale of
                Just staleBars -> toEvalOutcome True staleBars
                Nothing -> EvalTransientFail err
          | otherwise -> EvalNotFound

    toEvalOutcome :: Bool -> [OhlcvBar] -> EvalOutcome
    toEvalOutcome isStale bars =
      case computeIndicators cfg.indicatorConfig ticker bars of
        Nothing -> EvalNotFound
        Just ind -> EvalOk (computeSignal cfg.signalConfig ind) isStale

enrichWithAi :: EquityEnv -> [(SignalEvaluation, Bool)] -> IO [EquityInsightDTO]
enrichWithAi env evalPairs = do
  let cfg = env.equityConfig
  if not cfg.aiEnabled
    then
      let note = Just "AI summaries are disabled in configuration (equity.ai_enabled = false)."
       in pure (map (\(ev, isStale) -> applyStaleNote isStale (toInsightDTO ev Nothing note)) evalPairs)
    else do
      mKey <- env.lookupApiKeyFn cfg.aiApiKeyEnv
      case mKey of
        Nothing ->
          let note = Just ("AI summary skipped: environment variable " <> cfg.aiApiKeyEnv <> " is not set.")
           in pure (map (\(ev, isStale) -> applyStaleNote isStale (toInsightDTO ev Nothing note)) evalPairs)
        Just apiKey ->
          mapConcurrentlyBounded cfg.maxConcurrency (enrichPair env apiKey) evalPairs

enrichPair :: EquityEnv -> Text -> (SignalEvaluation, Bool) -> IO EquityInsightDTO
enrichPair env apiKey (ev, isStale) =
  applyStaleNote isStale <$> enrichOne env apiKey ev

enrichOne :: EquityEnv -> Text -> SignalEvaluation -> IO EquityInsightDTO
enrichOne env apiKey ev = do
  let cfg = env.equityConfig
      aiKey = mkAiKey cfg ev
  now <- env.nowFn
  mCached <- cacheLookupAt now aiKey env.aiCache
  case mCached of
    Just txt -> pure (toInsightDTO ev (Just txt) Nothing)
    Nothing -> do
      res <-
        singleFlight env.aiFlight aiKey $ do
          now' <- env.nowFn
          mCached2 <- cacheLookupAt now' aiKey env.aiCache
          case mCached2 of
            Just txt -> pure (Right (Just txt))
            Nothing -> do
              r <- env.generateAiFn apiKey cfg.aiModel ev
              case r of
                Right (Just txt) -> do
                  nowDone <- env.nowFn
                  cacheInsertAt nowDone (fromIntegral cfg.cacheTtlSeconds) cfg.maxCacheEntries aiKey txt env.aiCache
                  pure (Right (Just txt))
                other -> pure other
      case res of
        Right (Just txt) -> pure (toInsightDTO ev (Just txt) Nothing)
        Right Nothing -> pure (toInsightDTO ev Nothing (Just "AI summary could not be generated."))
        Left errMsg -> pure (toInsightDTO ev Nothing (Just errMsg))

applyStaleNote :: Bool -> EquityInsightDTO -> EquityInsightDTO
applyStaleNote False dto = dto
applyStaleNote True dto =
  dto
    { aiNote = case dto.aiNote of
        Nothing -> Just staleMarketDataNotice
        Just existing -> Just (existing <> " " <> staleMarketDataNotice)
    }

mkAiKey :: EquityConfig -> SignalEvaluation -> AiKey
mkAiKey cfg ev =
  let priceCents = round (ev.indicators.close * 100) :: Int
   in (ev.ticker, cfg.aiModel, ev.signal, ev.score, priceCents)

lookupNonEmptyEnvText :: Text -> IO (Maybe Text)
lookupNonEmptyEnvText name = do
  val <- lookupEnv (T.unpack name)
  pure $ case val of
    Just s ->
      let t = T.strip (T.pack s)
       in if T.null t then Nothing else Just t
    Nothing -> Nothing
