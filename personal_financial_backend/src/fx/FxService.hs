-- | Dynamic exchange-rate service with single-flight in-memory TTL caching,
-- PostgreSQL daily snapshot persistence, stale/DB/offline fallback, and
-- bounded historical backfill for accurate historical net-worth charts.
module FxService
  ( FxConfig (..),
    defaultFxConfig,
    FxEnv (..),
    newFxEnv,
    newStubFxEnv,
    newFullStubFxEnv,
    newStaticFxEnv,
    getFxRates,
    getFxHistory,
    syncTodaySnapshot,
    backfillDateRange,
  )
where

import Control.Concurrent.MVar (MVar, newMVar, withMVar)
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef, writeIORef)
import Data.List (nub)
import Data.Maybe (catMaybes)
import Data.Set (Set)
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.IO as TIO
import Data.Time (Day, UTCTime, addUTCTime, diffUTCTime, getCurrentTime, utctDay)
import Hasql.Pool (Pool)
import Network.HTTP.Client (Manager)
import System.IO (stderr)

import EquityCache (mapConcurrentlyBounded)
import Fx
  ( FxHistory,
    FxSnapshot (..),
    buildFxHistory,
    constantHistory,
    fallbackPerUsd,
    fallbackSource,
    ratesFor,
    rebaseSnapshot,
  )
import FxClient (FxProvider (..), fetchFxSnapshot, fetchHistoricalFxSnapshot)
import FxDTO (FxRates)
import FxRepo (findLatestFxSnapshot, listFxSnapshotDays, listFxSnapshotsUpTo, upsertFxSnapshot)

data FxConfig = FxConfig
  { fxProvider :: FxProvider,
    cacheTtlSeconds :: Int,
    retryBackoffSeconds :: Int,
    timeoutSeconds :: Int,
    historicalBackfill :: Bool,
    maxBackfillPerRequest :: Int
  }
  deriving stock (Eq, Show)

defaultFxConfig :: FxConfig
defaultFxConfig =
  FxConfig
    { fxProvider = FxProviderAuto,
      cacheTtlSeconds = 3600,
      retryBackoffSeconds = 60,
      timeoutSeconds = 8,
      historicalBackfill = True,
      maxBackfillPerRequest = 10
    }

data CachedFx = CachedFx
  { snapshot :: FxSnapshot,
    isLiveSnapshot :: Bool,
    expiresAt :: UTCTime
  }
  deriving stock (Eq, Show)

data FxEnv = FxEnv
  { fxConfig :: FxConfig,
    cacheRef :: IORef (Maybe CachedFx),
    missingDatesRef :: IORef (Set Day),
    refreshLock :: MVar (),
    fetchSnapshotFn :: IO (Either Text FxSnapshot),
    fetchHistoricalFn :: Day -> IO (Either Text FxSnapshot),
    persistSnapshotFn :: FxSnapshot -> UTCTime -> IO (Either Text ()),
    loadLatestDbFn :: IO (Either Text (Maybe (FxSnapshot, UTCTime))),
    loadHistoryDbFn :: Day -> IO (Either Text [FxSnapshot]),
    loadExistingDaysDbFn :: Day -> Day -> IO (Either Text [Day]),
    nowFn :: IO UTCTime,
    logWarningFn :: Text -> IO ()
  }

-- | Live environment backed by HTTP providers over the shared TLS 'Manager'
-- and PostgreSQL daily snapshot persistence (@fx_rate_snapshots@).
newFxEnv :: Pool -> Manager -> FxConfig -> IO FxEnv
newFxEnv pool manager cfg = do
  ref <- newIORef Nothing
  missingRef <- newIORef Set.empty
  lock <- newMVar ()
  pure
    FxEnv
      { fxConfig = cfg,
        cacheRef = ref,
        missingDatesRef = missingRef,
        refreshLock = lock,
        fetchSnapshotFn = fetchFxSnapshot manager cfg.timeoutSeconds cfg.fxProvider,
        fetchHistoricalFn = fetchHistoricalFxSnapshot manager cfg.timeoutSeconds cfg.fxProvider,
        persistSnapshotFn = \snap now -> mapDbErr <$> upsertFxSnapshot snap now pool,
        loadLatestDbFn = mapDbErr <$> findLatestFxSnapshot pool,
        loadHistoryDbFn = \maxD -> mapDbErr <$> listFxSnapshotsUpTo maxD pool,
        loadExistingDaysDbFn = \d1 d2 -> mapDbErr <$> listFxSnapshotDays d1 d2 pool,
        nowFn = getCurrentTime,
        logWarningFn = \msg -> TIO.hPutStrLn stderr ("[fx] " <> msg)
      }
  where
    mapDbErr :: (Show e) => Either e a -> Either Text a
    mapDbErr = either (Left . T.pack . show) Right

-- | Deterministic environment for unit/WAI tests (no outbound network or DB calls).
newStubFxEnv ::
  FxConfig ->
  IO (Either Text FxSnapshot) ->
  IO UTCTime ->
  IO FxEnv
newStubFxEnv cfg fetchFn clockFn =
  newFullStubFxEnv
    cfg
    fetchFn
    (\_ -> pure (Left "stub historical fetch"))
    (\_ _ -> pure (Right ()))
    (pure (Right Nothing))
    (\_ -> pure (Right []))
    (\_ _ -> pure (Right []))
    clockFn

-- | Fully injectable test environment (allows deterministic testing of DB persistence,
-- cold-start warm-up, DB fallback, and bounded historical backfill).
newFullStubFxEnv ::
  FxConfig ->
  IO (Either Text FxSnapshot) ->
  (Day -> IO (Either Text FxSnapshot)) ->
  (FxSnapshot -> UTCTime -> IO (Either Text ())) ->
  IO (Either Text (Maybe (FxSnapshot, UTCTime))) ->
  (Day -> IO (Either Text [FxSnapshot])) ->
  (Day -> Day -> IO (Either Text [Day])) ->
  IO UTCTime ->
  IO FxEnv
newFullStubFxEnv cfg fetchFn histFn persistFn latestDbFn historyDbFn daysDbFn clockFn = do
  ref <- newIORef Nothing
  missingRef <- newIORef Set.empty
  lock <- newMVar ()
  pure
    FxEnv
      { fxConfig = cfg,
        cacheRef = ref,
        missingDatesRef = missingRef,
        refreshLock = lock,
        fetchSnapshotFn = fetchFn,
        fetchHistoricalFn = histFn,
        persistSnapshotFn = persistFn,
        loadLatestDbFn = latestDbFn,
        loadHistoryDbFn = historyDbFn,
        loadExistingDaysDbFn = daysDbFn,
        nowFn = clockFn,
        logWarningFn = \_ -> pure ()
      }

-- | Static sample-rate environment (zero network or DB calls; mirrors @fx.provider = "static"@).
newStaticFxEnv :: IO FxEnv
newStaticFxEnv =
  newStubFxEnv
    defaultFxConfig {fxProvider = FxProviderStatic}
    (pure (Left "static mode"))
    getCurrentTime

-- | Return current exchange rates re-based to @base@.
getFxRates :: FxEnv -> Text -> IO FxRates
getFxRates env base =
  case env.fxConfig.fxProvider of
    FxProviderStatic -> do
      today <- utctDay <$> env.nowFn
      pure (ratesFor base today)
    _ -> do
      snap <- getCurrentSnapshot env
      pure (rebaseSnapshot base snap)

-- | Return current + historical FX rates for @dates@ re-based to @base@.
-- Loads persisted daily snapshots from PostgreSQL and optionally performs bounded
-- on-demand historical backfill for missing past dates.
getFxHistory :: FxEnv -> Text -> [Day] -> IO FxHistory
getFxHistory env base rawDates =
  case env.fxConfig.fxProvider of
    FxProviderStatic -> do
      today <- utctDay <$> env.nowFn
      pure (constantHistory (ratesFor base today))
    _ -> do
      now <- env.nowFn
      let today = utctDay now
      currentSnap <- getCurrentSnapshot env
      let maxDay = foldr max (max today currentSnap.asOf) rawDates
      dbSnaps <-
        env.loadHistoryDbFn maxDay >>= \case
          Right rows -> pure rows
          Left err -> do
            env.logWarningFn ("could not load historical FX snapshots from DB (" <> err <> ")")
            pure []
      let existingDays = Set.fromList (currentSnap.asOf : map (.asOf) dbSnaps)
      backfilled <- backfillMissingDates env now today existingDays rawDates
      pure (buildFxHistory base currentSnap (dbSnaps ++ backfilled))

-- | Fetch today's live snapshot and persist it into PostgreSQL (used by CLI @fx snapshot@).
syncTodaySnapshot :: FxEnv -> IO (Either Text FxSnapshot)
syncTodaySnapshot env = do
  now <- env.nowFn
  env.fetchSnapshotFn >>= \case
    Left err -> pure (Left err)
    Right snap -> do
      env.persistSnapshotFn snap now >>= \case
        Left dbErr -> pure (Left ("fetched FX snapshot but DB save failed: " <> dbErr))
        Right () -> do
          let ttl = fromIntegral (max 0 env.fxConfig.cacheTtlSeconds)
          whenPositive ttl $
            writeIORef
              env.cacheRef
              (Just CachedFx {snapshot = snap, isLiveSnapshot = True, expiresAt = addUTCTime ttl now})
          pure (Right snap)

-- | Bulk backfill historical snapshots for every date in @[fromDay, toDay]@ not already
-- stored in PostgreSQL (used by CLI @fx backfill@). Returns @(fetched, skipped, failed)@.
backfillDateRange :: FxEnv -> Day -> Day -> IO (Int, Int, Int)
backfillDateRange env fromDay toDay
  | fromDay > toDay = pure (0, 0, 0)
  | env.fxConfig.fxProvider == FxProviderStatic = do
      let n = length [fromDay .. toDay]
      env.logWarningFn "fx.provider is static; skipping historical backfill"
      pure (0, 0, n)
  | otherwise = do
      let allDays = [fromDay .. toDay]
      env.loadExistingDaysDbFn fromDay toDay >>= \case
        Left err -> do
          env.logWarningFn
            ( "could not query fx_rate_snapshots ("
                <> err
                <> ") -- run 'wanaka-personal-financial-backend migrate up' first"
            )
          pure (0, 0, length allDays)
        Right ds -> do
          let existing = Set.fromList ds
              toFetch = filter (`Set.notMember` existing) allDays
              skipped = length allDays - length toFetch
          now <- env.nowFn
          results <- mapConcurrentlyBounded 4 (backfillOne env now) toFetch
          let fetched = length [() | Right _ <- results]
              failures = [(d, e) | Left (d, e) <- results]
              failed = length failures
          case failures of
            [] -> pure ()
            (firstDay, firstErr) : rest ->
              let moreSuffix =
                    if null rest
                      then ""
                      else " (and " <> T.pack (show (length rest)) <> " other dates)"
               in env.logWarningFn
                    ( "backfill failed for "
                        <> T.pack (show firstDay)
                        <> moreSuffix
                        <> ": "
                        <> firstErr
                    )
          pure (fetched, skipped, failed)

backfillOne :: FxEnv -> UTCTime -> Day -> IO (Either (Day, Text) FxSnapshot)
backfillOne env now targetDay =
  env.fetchHistoricalFn targetDay >>= \case
    Left err -> pure (Left (targetDay, err))
    Right snap ->
      env.persistSnapshotFn snap now >>= \case
        Left dbErr -> pure (Left (targetDay, "DB save failed: " <> dbErr))
        Right () -> pure (Right snap)

-- ---------------------------------------------------------- Internal cache

getCurrentSnapshot :: FxEnv -> IO FxSnapshot
getCurrentSnapshot env = do
  now <- env.nowFn
  mCached <- readIORef env.cacheRef
  case mCached of
    Just cached | now < cached.expiresAt -> pure cached.snapshot
    _ ->
      withMVar env.refreshLock $ \_ -> do
        now' <- env.nowFn
        mCached' <- readIORef env.cacheRef
        case mCached' of
          Just cached | now' < cached.expiresAt -> pure cached.snapshot
          mPrev -> refreshSnapshot env now' mPrev

refreshSnapshot :: FxEnv -> UTCTime -> Maybe CachedFx -> IO FxSnapshot
refreshSnapshot env now mPrev = do
  let cfg = env.fxConfig
      ttl = fromIntegral (max 0 cfg.cacheTtlSeconds)
      backoff = fromIntegral (max 0 cfg.retryBackoffSeconds)
  -- On cold start (no in-memory cache yet), warm from PostgreSQL if a fresh-enough
  -- snapshot was already persisted within the TTL window.
  mWarmDb <- case mPrev of
    Nothing | ttl > 0 -> do
      env.loadLatestDbFn >>= \case
        Right (Just (dbSnap, fetchedAt))
          | diffUTCTime now fetchedAt < ttl -> do
              let remExp = addUTCTime ttl fetchedAt
              writeIORef
                env.cacheRef
                (Just CachedFx {snapshot = dbSnap, isLiveSnapshot = True, expiresAt = remExp})
              pure (Just dbSnap)
        _ -> pure Nothing
    _ -> pure Nothing
  case mWarmDb of
    Just snap -> pure snap
    Nothing -> do
      res <- env.fetchSnapshotFn
      case res of
        Right fresh -> do
          -- Best-effort write-through persistence to PostgreSQL.
          env.persistSnapshotFn fresh now >>= \case
            Right () -> pure ()
            Left dbErr -> env.logWarningFn ("failed to persist daily FX snapshot (" <> dbErr <> ")")
          whenPositive ttl $
            writeIORef
              env.cacheRef
              (Just CachedFx {snapshot = fresh, isLiveSnapshot = True, expiresAt = addUTCTime ttl now})
          pure fresh
        Left err ->
          fallbackOnError env now backoff err mPrev

fallbackOnError :: FxEnv -> UTCTime -> Double -> Text -> Maybe CachedFx -> IO FxSnapshot
fallbackOnError env now backoffSecs err mPrev =
  let backoff = realToFrac backoffSecs
   in case mPrev of
        Just prev | prev.isLiveSnapshot -> do
          let staleSnap = markCached prev.snapshot
          env.logWarningFn ("refresh failed (" <> err <> "); serving stale cached rates from " <> prev.snapshot.source)
          whenPositive backoff $
            writeIORef
              env.cacheRef
              (Just CachedFx {snapshot = staleSnap, isLiveSnapshot = True, expiresAt = addUTCTime backoff now})
          pure staleSnap
        _ -> do
          -- Cold-start upstream failure: prefer most recent persisted DB snapshot over hardcoded fallback.
          mDb <- env.loadLatestDbFn
          case mDb of
            Right (Just (dbSnap, _)) -> do
              let cachedDbSnap = markCached dbSnap
              env.logWarningFn ("live fetch failed (" <> err <> "); serving persisted DB snapshot from " <> T.pack (show dbSnap.asOf))
              whenPositive backoff $
                writeIORef
                  env.cacheRef
                  (Just CachedFx {snapshot = cachedDbSnap, isLiveSnapshot = True, expiresAt = addUTCTime backoff now})
              pure cachedDbSnap
            _ -> do
              let fallbackSnap =
                    FxSnapshot
                      { asOf = utctDay now,
                        source = fallbackSource,
                        perUsdRates = fallbackPerUsd
                      }
              env.logWarningFn ("live fetch failed (" <> err <> "); serving offline fallback sample rates")
              whenPositive backoff $
                writeIORef
                  env.cacheRef
                  (Just CachedFx {snapshot = fallbackSnap, isLiveSnapshot = False, expiresAt = addUTCTime backoff now})
              pure fallbackSnap

backfillMissingDates :: FxEnv -> UTCTime -> Day -> Set Day -> [Day] -> IO [FxSnapshot]
backfillMissingDates env now today existingDays rawDates
  | not env.fxConfig.historicalBackfill || env.fxConfig.maxBackfillPerRequest <= 0 = pure []
  | otherwise = do
      knownMissing <- readIORef env.missingDatesRef
      let candidates =
            take env.fxConfig.maxBackfillPerRequest
              . nub
              . filter (\d -> d < today && Set.notMember d existingDays && Set.notMember d knownMissing)
              $ rawDates
      if null candidates
        then pure []
        else catMaybes <$> mapConcurrentlyBounded 4 (fetchAndPersistOne env now) candidates

fetchAndPersistOne :: FxEnv -> UTCTime -> Day -> IO (Maybe FxSnapshot)
fetchAndPersistOne env now targetDay =
  env.fetchHistoricalFn targetDay >>= \case
    Left _ -> do
      markDateMissing env targetDay
      pure Nothing
    Right snap -> do
      -- If the provider returned an earlier business day (e.g. Friday for a Sunday query),
      -- remember targetDay so we don't re-query the weekend date on every request.
      if snap.asOf /= targetDay
        then markDateMissing env targetDay
        else pure ()
      env.persistSnapshotFn snap now >>= \case
        Right () -> pure ()
        Left dbErr -> env.logWarningFn ("failed to persist historical FX snapshot for " <> T.pack (show snap.asOf) <> " (" <> dbErr <> ")")
      pure (Just snap)

markDateMissing :: FxEnv -> Day -> IO ()
markDateMissing env d =
  atomicModifyIORef' env.missingDatesRef (\s -> (Set.insert d s, ()))

markCached :: FxSnapshot -> FxSnapshot
markCached snap
  | " (cached)" `T.isSuffixOf` snap.source = snap
  | otherwise = snap {source = snap.source <> " (cached)"}

whenPositive :: (Ord a, Num a, Applicative f) => a -> f () -> f ()
whenPositive n action
  | n > 0 = action
  | otherwise = pure ()
