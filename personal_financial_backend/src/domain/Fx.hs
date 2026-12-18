-- | Pure exchange-rate math, snapshot re-basing, historical rate lookup,
-- and offline fallback rates.
-- Live fetching, PostgreSQL persistence, and TTL caching live in 'FxClient' and 'FxService'.
module Fx
  ( FxSnapshot (..),
    FxHistory (..),
    constantHistory,
    buildFxHistory,
    lookupFxOn,
    toBaseOn,
    rebaseSnapshot,
    ratesFor,
    toBase,
    sampleSource,
    fallbackSource,
    fallbackPerUsd,
    sanitizePerUsdRates,
  )
where

import Data.Char (isAsciiUpper)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as T
import Data.Time (Day)

import FxDTO (FxRates (..))

-- | A USD-anchored exchange rate snapshot returned by a live provider or fallback.
data FxSnapshot = FxSnapshot
  { asOf :: Day,
    source :: Text,
    perUsdRates :: Map.Map Text Double
  }
  deriving stock (Eq, Show)

-- | Current exchange rates plus dated historical snapshots, all already re-based
-- to the summary currency.
data FxHistory = FxHistory
  { currentRates :: FxRates,
    snapshots :: Map.Map Day FxRates
  }
  deriving stock (Eq, Show)

-- | A history with a single constant rate table (used in static mode and pure unit tests).
constantHistory :: FxRates -> FxHistory
constantHistory fx =
  FxHistory
    { currentRates = fx,
      snapshots = Map.singleton fx.asOf fx
    }

-- | Re-base a current snapshot and all persisted historical snapshots to @base@.
-- The current snapshot is also included in @snapshots@ keyed by its @asOf@ date.
buildFxHistory :: Text -> FxSnapshot -> [FxSnapshot] -> FxHistory
buildFxHistory base currentSnap histSnaps =
  let currentFx = rebaseSnapshot base currentSnap
      rebasedList =
        [ (s.asOf, rebaseSnapshot base s)
          | s <- histSnaps
        ]
      snapMap = Map.insert currentSnap.asOf currentFx (Map.fromList rebasedList)
   in FxHistory
        { currentRates = currentFx,
          snapshots = snapMap
        }

-- | Closest historical 'FxRates' on or before @day@.
-- Falls back to the earliest available snapshot if @day@ precedes all recorded
-- snapshots, and finally to 'currentRates' if the snapshot map is empty.
lookupFxOn :: FxHistory -> Day -> FxRates
lookupFxOn hist day =
  case Map.lookupLE day hist.snapshots of
    Just (_, fx) -> fx
    Nothing ->
      case Map.lookupMin hist.snapshots of
        Just (_, earliest) -> earliest
        Nothing -> hist.currentRates

-- | Conversion factor from @from@ into the history's base currency on @day@.
-- Uses the closest historical rate on or before @day@, falling back per-currency
-- to 'currentRates' if that historical snapshot omitted @from@.
toBaseOn :: FxHistory -> Day -> Text -> Maybe Double
toBaseOn hist day from =
  case toBase (lookupFxOn hist day) from of
    Just f -> Just f
    Nothing -> toBase hist.currentRates from

sampleSource :: Text
sampleSource = "Sample rates (not market data)"

fallbackSource :: Text
fallbackSource = "Fallback sample rates (offline)"

-- | Offline fallback units of each currency per 1 USD (used only when live
-- providers are unreachable on a cold cache or when @fx.provider = "static"@).
fallbackPerUsd :: Map.Map Text Double
fallbackPerUsd =
  Map.fromList
    [ ("USD", 1.0),
      ("EUR", 0.92),
      ("GBP", 0.79),
      ("ARS", 1050.0),
      ("BRL", 5.4),
      ("MXN", 18.5),
      ("CAD", 1.38),
      ("AUD", 1.52),
      ("CHF", 0.88),
      ("JPY", 150.0)
    ]

-- | Normalize raw provider rate keys to 3-letter uppercase ASCII codes and drop
-- non-positive or non-finite values. Ensures @USD = 1.0@ when any valid rates exist.
sanitizePerUsdRates :: Map.Map Text Double -> Map.Map Text Double
sanitizePerUsdRates raw =
  let cleaned =
        Map.fromList
          [ (code, rate)
            | (k, rate) <- Map.toList raw,
              let code = T.toUpper (T.strip k),
              isIso3 code,
              isPositiveFinite rate
          ]
   in if Map.null cleaned
        then Map.empty
        else Map.insert "USD" 1.0 cleaned

-- | Re-base a USD-anchored 'FxSnapshot' to @base@. An unknown base gets empty rates.
rebaseSnapshot :: Text -> FxSnapshot -> FxRates
rebaseSnapshot base snap =
  let validRates = Map.filter isPositiveFinite snap.perUsdRates
      rebased = case Map.lookup base validRates of
        Nothing -> Map.empty
        Just b -> Map.insert base 1.0 (Map.map (/ b) validRates)
   in FxRates
        { base = base,
          asOf = snap.asOf,
          source = snap.source,
          rates = rebased
        }

-- | Static sample rates re-based to @base@. An unknown base gets empty rates.
ratesFor :: Text -> Day -> FxRates
ratesFor base today =
  rebaseSnapshot
    base
    FxSnapshot
      { asOf = today,
        source = sampleSource,
        perUsdRates = fallbackPerUsd
      }

-- | Factor converting 1 unit of @from@ into the rates' base, if known.
toBase :: FxRates -> Text -> Maybe Double
toBase fx from
  | from == fx.base = Just 1
  | otherwise = case Map.lookup from fx.rates of
      Just r | isPositiveFinite r -> Just (1 / r)
      _ -> Nothing

isIso3 :: Text -> Bool
isIso3 t = T.length t == 3 && T.all isAsciiUpper t

isPositiveFinite :: Double -> Bool
isPositiveFinite x = x > 0 && not (isNaN x || isInfinite x)
