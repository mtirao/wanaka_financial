-- | Persistence for daily USD-anchored FX rate snapshots (@fx_rate_snapshots@).
module FxRepo
  ( upsertFxSnapshot,
    findLatestFxSnapshot,
    listFxSnapshotsUpTo,
    listFxSnapshotDays,
  )
where

import Data.Functor.Contravariant ((>$<))
import Data.Maybe (listToMaybe)
import Data.Time (Day, UTCTime)
import Hasql.Pool (Pool, UsageError, use)
import Hasql.Session (statement)
import Rel8
import Prelude hiding (filter, null)

import Fx (FxSnapshot (..))
import Tables

toDomainSnapshot :: FxRateSnapshot Result -> FxSnapshot
toDomainSnapshot row =
  FxSnapshot
    { asOf = row.asOf,
      source = row.source,
      perUsdRates = fromJSONBEncoded row.rates
    }

-- | Persist or refresh the daily USD-anchored snapshot for @snap.asOf@.
upsertFxSnapshot :: FxSnapshot -> UTCTime -> Pool -> IO (Either UsageError ())
upsertFxSnapshot snap now pool =
  let row =
        FxRateSnapshot
          { asOf = snap.asOf,
            source = snap.source,
            rates = JSONBEncoded snap.perUsdRates,
            fetchedAt = now
          }
   in use pool . statement () . run_ $
        insert
          Insert
            { into = fxRateSnapshotSchema,
              rows = values [lit row],
              onConflict =
                DoUpdate
                  Upsert
                    { conflict = OnConstraint "fx_rate_snapshots_pkey",
                      set = \new _old -> new,
                      updateWhere = \_new _old -> lit True
                    },
              returning = NoReturning
            }

-- | Most recent persisted snapshot (for cold-start cache warming and offline fallback).
findLatestFxSnapshot :: Pool -> IO (Either UsageError (Maybe (FxSnapshot, UTCTime)))
findLatestFxSnapshot pool =
  fmap (fmap (\r -> (toDomainSnapshot r, r.fetchedAt)) . listToMaybe)
    <$> ( use pool . statement () . run . select . limit 1 . orderBy ((.asOf) >$< desc) $
            each fxRateSnapshotSchema
        )

-- | All persisted snapshots on or before @maxDay@, ordered oldest first.
listFxSnapshotsUpTo :: Day -> Pool -> IO (Either UsageError [FxSnapshot])
listFxSnapshotsUpTo maxDay pool =
  fmap (map toDomainSnapshot)
    <$> ( use pool . statement () . run . select . orderBy ((.asOf) >$< asc) $ do
            row <- each fxRateSnapshotSchema
            where_ (row.asOf <=. lit maxDay)
            pure row
        )

-- | Dates already present in @fx_rate_snapshots@ within @[fromDay, toDay]@.
listFxSnapshotDays :: Day -> Day -> Pool -> IO (Either UsageError [Day])
listFxSnapshotDays fromDay toDay pool =
  use pool . statement () . run . select . orderBy asc $ do
    row <- each fxRateSnapshotSchema
    where_ (row.asOf >=. lit fromDay &&. row.asOf <=. lit toDay)
    pure row.asOf
