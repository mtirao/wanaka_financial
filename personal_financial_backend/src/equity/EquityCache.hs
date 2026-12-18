-- | Lock-free in-memory TTL cache, single-flight request coalescing, and
-- bounded-concurrency helper for equity market data and AI narrative summaries.
module EquityCache
  ( TtlCache,
    CacheLookupResult (..),
    newTtlCache,
    cacheLookup,
    cacheLookupAt,
    cacheLookupWithStaleAt,
    cacheInsert,
    cacheInsertAt,
    cacheInsertWithStaleAt,
    cacheSize,
    SingleFlight,
    newSingleFlight,
    singleFlight,
    mapConcurrentlyBounded,
  )
where

import Control.Concurrent.Async (mapConcurrently)
import Control.Concurrent.MVar (MVar, modifyMVar, modifyMVar_, newEmptyMVar, newMVar, readMVar, tryPutMVar)
import Control.Concurrent.QSem (newQSem, signalQSem, waitQSem)
import Control.Exception (SomeException, bracket_, finally, mask, throwIO, try)
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef)
import Data.List (sortOn)
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as Map
import Data.Time (NominalDiffTime, UTCTime, addUTCTime, getCurrentTime)

newtype TtlCache k v = TtlCache (IORef (Map k (UTCTime, v)))

data CacheLookupResult v
  = CacheFresh v
  | CacheStale v
  | CacheMiss
  deriving stock (Eq, Show)

newTtlCache :: IO (TtlCache k v)
newTtlCache = TtlCache <$> newIORef Map.empty

cacheSize :: TtlCache k v -> IO Int
cacheSize (TtlCache ref) = Map.size <$> readIORef ref

cacheLookup :: (Ord k) => k -> TtlCache k v -> IO (Maybe v)
cacheLookup key cache = do
  now <- getCurrentTime
  cacheLookupAt now key cache

-- | Deterministic lookup with an explicit timestamp (used in unit tests).
-- Expired entries are lazily removed.
cacheLookupAt :: (Ord k) => UTCTime -> k -> TtlCache k v -> IO (Maybe v)
cacheLookupAt now key (TtlCache ref) =
  atomicModifyIORef' ref $ \m ->
    case Map.lookup key m of
      Nothing -> (m, Nothing)
      Just (expiresAt, val)
        | now < expiresAt -> (m, Just val)
        | otherwise -> (Map.delete key m, Nothing)

-- | Lookup distinguishing fresh entries (@now < expiresAt@) from stale entries
-- still within @staleGrace@ (@expiresAt <= now < expiresAt + staleGrace@).
cacheLookupWithStaleAt ::
  (Ord k) =>
  UTCTime ->
  NominalDiffTime ->
  k ->
  TtlCache k v ->
  IO (CacheLookupResult v)
cacheLookupWithStaleAt now staleGrace key (TtlCache ref) =
  atomicModifyIORef' ref $ \m ->
    case Map.lookup key m of
      Nothing -> (m, CacheMiss)
      Just (expiresAt, val)
        | now < expiresAt -> (m, CacheFresh val)
        | staleGrace > 0 && now < addUTCTime staleGrace expiresAt -> (m, CacheStale val)
        | otherwise -> (Map.delete key m, CacheMiss)

cacheInsert :: (Ord k) => NominalDiffTime -> Int -> k -> v -> TtlCache k v -> IO ()
cacheInsert ttl maxEntries key val cache = do
  now <- getCurrentTime
  cacheInsertAt now ttl maxEntries key val cache

-- | Insert a value with the given TTL. Prunes expired entries and evicts the
-- soonest-to-expire entries if the cache would exceed @maxEntries@.
cacheInsertAt :: (Ord k) => UTCTime -> NominalDiffTime -> Int -> k -> v -> TtlCache k v -> IO ()
cacheInsertAt now ttl maxEntries key val =
  cacheInsertWithStaleAt now ttl 0 maxEntries key val

-- | Insert a value while retaining stale entries up to @staleGrace@ past their fresh TTL.
cacheInsertWithStaleAt ::
  (Ord k) =>
  UTCTime ->
  NominalDiffTime ->
  NominalDiffTime ->
  Int ->
  k ->
  v ->
  TtlCache k v ->
  IO ()
cacheInsertWithStaleAt now ttl staleGrace maxEntries key val (TtlCache ref)
  | ttl <= 0 || maxEntries <= 0 = pure ()
  | otherwise =
      let expiresAt = addUTCTime ttl now
          keepGrace = max 0 staleGrace
       in atomicModifyIORef' ref $ \m ->
            let live = Map.filter (\(expT, _) -> now < addUTCTime keepGrace expT) m
                updated = Map.insert key (expiresAt, val) live
                trimmed
                  | Map.size updated <= maxEntries = updated
                  | otherwise =
                      let excess = Map.size updated - maxEntries
                          oldestKeys = map fst . take excess . sortOn (fst . snd) $ Map.toList updated
                       in foldr Map.delete updated oldestKeys
             in (trimmed, ())

-- | In-flight request deduplicator: concurrent callers for the same key share
-- a single execution of the underlying IO action.
newtype SingleFlight k v = SingleFlight (MVar (Map k (MVar (Either SomeException v))))

newSingleFlight :: IO (SingleFlight k v)
newSingleFlight = SingleFlight <$> newMVar Map.empty

-- | Execute @action@ at most once concurrently for @key@. Any concurrent caller
-- arriving while @key@ is in flight waits for and receives the leader's result
-- (or exception). Always cleans up in @finally@ so waiters never deadlock.
singleFlight :: (Ord k) => SingleFlight k v -> k -> IO v -> IO v
singleFlight (SingleFlight flightsVar) key action = mask $ \restore -> do
  role <- modifyMVar flightsVar $ \m ->
    case Map.lookup key m of
      Just resVar -> pure (m, Left resVar)
      Nothing -> do
        resVar <- newEmptyMVar
        pure (Map.insert key resVar m, Right resVar)
  case role of
    Left resVar -> do
      res <- restore (readMVar resVar)
      either throwIO pure res
    Right resVar -> do
      eRes <-
        try (restore action)
          `finally` modifyMVar_ flightsVar (pure . Map.delete key)
      _ <- tryPutMVar resVar eRes
      either throwIO pure eRes

-- | Run an IO action across a list with at most @limit@ concurrent workers,
-- preserving the input order in the output list.
mapConcurrentlyBounded :: Int -> (a -> IO b) -> [a] -> IO [b]
mapConcurrentlyBounded limit action xs = do
  sem <- newQSem (max 1 limit)
  mapConcurrently (\x -> bracket_ (waitQSem sem) (signalQSem sem) (action x)) xs
