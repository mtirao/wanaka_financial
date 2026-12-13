-- | Lock-free in-memory TTL cache and bounded-concurrency helper for equity market
-- data and AI narrative summaries.
module EquityCache
  ( TtlCache,
    newTtlCache,
    cacheLookup,
    cacheLookupAt,
    cacheInsert,
    cacheInsertAt,
    cacheSize,
    mapConcurrentlyBounded,
  )
where

import Control.Concurrent.Async (mapConcurrently)
import Control.Concurrent.QSem (newQSem, signalQSem, waitQSem)
import Control.Exception (bracket_)
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef)
import Data.List (sortOn)
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as Map
import Data.Time (NominalDiffTime, UTCTime, addUTCTime, getCurrentTime)

newtype TtlCache k v = TtlCache (IORef (Map k (UTCTime, v)))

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

cacheInsert :: (Ord k) => NominalDiffTime -> Int -> k -> v -> TtlCache k v -> IO ()
cacheInsert ttl maxEntries key val cache = do
  now <- getCurrentTime
  cacheInsertAt now ttl maxEntries key val cache

-- | Insert a value with the given TTL. Prunes expired entries and evicts the
-- soonest-to-expire entries if the cache would exceed @maxEntries@.
cacheInsertAt :: (Ord k) => UTCTime -> NominalDiffTime -> Int -> k -> v -> TtlCache k v -> IO ()
cacheInsertAt now ttl maxEntries key val (TtlCache ref)
  | ttl <= 0 || maxEntries <= 0 = pure ()
  | otherwise =
      let expiresAt = addUTCTime ttl now
       in atomicModifyIORef' ref $ \m ->
            let live = Map.filter (\(expT, _) -> now < expT) m
                updated = Map.insert key (expiresAt, val) live
                trimmed
                  | Map.size updated <= maxEntries = updated
                  | otherwise =
                      let excess = Map.size updated - maxEntries
                          oldestKeys = map fst . take excess . sortOn (fst . snd) $ Map.toList updated
                       in foldr Map.delete updated oldestKeys
             in (trimmed, ())

-- | Run an IO action across a list with at most @limit@ concurrent workers,
-- preserving the input order in the output list.
mapConcurrentlyBounded :: Int -> (a -> IO b) -> [a] -> IO [b]
mapConcurrentlyBounded limit action xs = do
  sem <- newQSem (max 1 limit)
  mapConcurrently (\x -> bracket_ (waitQSem sem) (signalQSem sem) (action x)) xs
