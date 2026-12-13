-- | Orchestrates equity market data fetching, indicator/signal computation,
-- optional Claude AI enrichment, bounded concurrency, and in-memory TTL caching.
module EquityService
  ( EquityConfig (..),
    defaultEquityConfig,
    EquityEnv (..),
    newEquityEnv,
    newStubEquityEnv,
    analyzeTickers,
  )
where

import Data.Maybe (catMaybes)
import Data.Text (Text)
import qualified Data.Text as T
import Network.HTTP.Client (Manager)
import System.Environment (lookupEnv)

import AnthropicClient (generateAiSummary)
import EquityCache (TtlCache, cacheInsert, cacheLookup, mapConcurrentlyBounded, newTtlCache)
import EquityIndicators (IndicatorConfig, IndicatorSnapshot (..), OhlcvBar, computeIndicators, defaultIndicatorConfig)
import EquityInsightDTO (EquityInsightDTO, toInsightDTO)
import EquitySignals (EquitySignal, SignalConfig, SignalEvaluation (..), computeSignal, defaultSignalConfig)
import YahooFinanceClient (fetchYahooBars)

data EquityConfig = EquityConfig
  { fetchPeriod :: Text,
    fetchInterval :: Text,
    cacheTtlSeconds :: Int,
    maxCacheEntries :: Int,
    maxConcurrency :: Int,
    aiEnabled :: Bool,
    aiModel :: Text,
    aiApiKeyEnv :: Text,
    indicatorConfig :: IndicatorConfig,
    signalConfig :: SignalConfig
  }
  deriving stock (Eq, Show)

defaultEquityConfig :: EquityConfig
defaultEquityConfig =
  EquityConfig
    { fetchPeriod = "6mo",
      fetchInterval = "1d",
      cacheTtlSeconds = 300,
      maxCacheEntries = 500,
      maxConcurrency = 4,
      aiEnabled = True,
      aiModel = "claude-sonnet-5-5",
      aiApiKeyEnv = "ANTHROPIC_API_KEY",
      indicatorConfig = defaultIndicatorConfig,
      signalConfig = defaultSignalConfig
    }

data EquityEnv = EquityEnv
  { equityConfig :: EquityConfig,
    barsCache :: TtlCache (Text, Text, Text) [OhlcvBar],
    aiCache :: TtlCache (Text, Text, EquitySignal, Int, Int) Text,
    fetchBarsFn :: Text -> Text -> Text -> IO (Either Text [OhlcvBar]),
    generateAiFn :: Text -> Text -> SignalEvaluation -> IO (Either Text (Maybe Text)),
    lookupApiKeyFn :: Text -> IO (Maybe Text)
  }

-- | Live environment backed by Yahoo Finance and Anthropic over a shared TLS Manager.
newEquityEnv :: Manager -> EquityConfig -> IO EquityEnv
newEquityEnv manager cfg = do
  bCache <- newTtlCache
  aCache <- newTtlCache
  pure
    EquityEnv
      { equityConfig = cfg,
        barsCache = bCache,
        aiCache = aCache,
        fetchBarsFn = fetchYahooBars manager,
        generateAiFn = generateAiSummary manager,
        lookupApiKeyFn = lookupNonEmptyEnvText
      }

-- | Deterministic environment for unit/WAI tests (no outbound network calls).
newStubEquityEnv ::
  EquityConfig ->
  (Text -> Text -> Text -> IO (Either Text [OhlcvBar])) ->
  (Text -> Text -> SignalEvaluation -> IO (Either Text (Maybe Text))) ->
  (Text -> IO (Maybe Text)) ->
  IO EquityEnv
newStubEquityEnv cfg fetchFn aiFn keyFn = do
  bCache <- newTtlCache
  aCache <- newTtlCache
  pure
    EquityEnv
      { equityConfig = cfg,
        barsCache = bCache,
        aiCache = aCache,
        fetchBarsFn = fetchFn,
        generateAiFn = aiFn,
        lookupApiKeyFn = keyFn
      }

-- | Analyze one or more tickers with bounded concurrency and in-memory TTL caching.
-- Tickers with no available market data are skipped (matching @equity-insights@).
analyzeTickers :: EquityEnv -> Bool -> [Text] -> IO [EquityInsightDTO]
analyzeTickers env wantAi tickers = do
  let cfg = env.equityConfig
  evals <- catMaybes <$> mapConcurrentlyBounded cfg.maxConcurrency (evaluateOne env) tickers
  if not wantAi || null evals
    then pure (map (\ev -> toInsightDTO ev Nothing Nothing) evals)
    else enrichWithAi env evals

evaluateOne :: EquityEnv -> Text -> IO (Maybe SignalEvaluation)
evaluateOne env ticker = do
  let cfg = env.equityConfig
      cacheKey = (ticker, cfg.fetchPeriod, cfg.fetchInterval)
  mCached <- cacheLookup cacheKey env.barsCache
  mBars <- case mCached of
    Just bars -> pure (Just bars)
    Nothing -> do
      res <- env.fetchBarsFn ticker cfg.fetchPeriod cfg.fetchInterval
      case res of
        Right bars | not (null bars) -> do
          cacheInsert (fromIntegral cfg.cacheTtlSeconds) cfg.maxCacheEntries cacheKey bars env.barsCache
          pure (Just bars)
        _ -> pure Nothing
  pure $ do
    bars <- mBars
    ind <- computeIndicators cfg.indicatorConfig ticker bars
    pure (computeSignal cfg.signalConfig ind)

enrichWithAi :: EquityEnv -> [SignalEvaluation] -> IO [EquityInsightDTO]
enrichWithAi env evals = do
  let cfg = env.equityConfig
  if not cfg.aiEnabled
    then
      let note = Just "AI summaries are disabled in configuration (equity.ai_enabled = false)."
       in pure (map (\ev -> toInsightDTO ev Nothing note) evals)
    else do
      mKey <- env.lookupApiKeyFn cfg.aiApiKeyEnv
      case mKey of
        Nothing ->
          let note = Just ("AI summary skipped: environment variable " <> cfg.aiApiKeyEnv <> " is not set.")
           in pure (map (\ev -> toInsightDTO ev Nothing note) evals)
        Just apiKey ->
          mapConcurrentlyBounded cfg.maxConcurrency (enrichOne env apiKey) evals

enrichOne :: EquityEnv -> Text -> SignalEvaluation -> IO EquityInsightDTO
enrichOne env apiKey ev = do
  let cfg = env.equityConfig
      priceCents = round (ev.indicators.close * 100) :: Int
      aiKey = (ev.ticker, cfg.aiModel, ev.signal, ev.score, priceCents)
  mCached <- cacheLookup aiKey env.aiCache
  case mCached of
    Just txt -> pure (toInsightDTO ev (Just txt) Nothing)
    Nothing -> do
      res <- env.generateAiFn apiKey cfg.aiModel ev
      case res of
        Right (Just txt) -> do
          cacheInsert (fromIntegral cfg.cacheTtlSeconds) cfg.maxCacheEntries aiKey txt env.aiCache
          pure (toInsightDTO ev (Just txt) Nothing)
        Right Nothing ->
          pure (toInsightDTO ev Nothing (Just "AI summary could not be generated."))
        Left errMsg ->
          pure (toInsightDTO ev Nothing (Just errMsg))

lookupNonEmptyEnvText :: Text -> IO (Maybe Text)
lookupNonEmptyEnvText name = do
  val <- lookupEnv (T.unpack name)
  pure $ case val of
    Just s ->
      let t = T.strip (T.pack s)
       in if T.null t then Nothing else Just t
    Nothing -> Nothing
