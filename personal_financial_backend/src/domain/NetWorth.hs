-- | Builds the net-worth summary from a user's assets/debts, all their
-- valuations, and all recorded expenses:
--
-- * totals and 'byCategory' use each item's current value (latest @valuedAt@,
--   ties: latest created), converted to the summary currency;
-- * 'totalExpenses' sums all recorded expenses converted to the summary currency,
--   and @netWorth = totalAssets - totalLiabilities - totalExpenses@;
-- * 'history' has one point per date on which any valuation or expense exists;
--   on each date every holding counts at its latest valuation on or before that
--   date (0 before its first), and expenses accumulate through that date;
-- * every amount uses today's rates; items and expenses in a currency without a
--   rate are left out of everything and their currency is listed in 'missingRates'.
module NetWorth (summarize) where

import Data.List (sortOn)
import qualified Data.Map.Strict as Map
import Data.Maybe (fromMaybe, listToMaybe, mapMaybe)
import Data.Ord (Down (..))
import Data.Scientific (toRealFloat)
import qualified Data.Set as Set
import Data.Text (Text)
import Data.Time (Day)
import Rel8 (Result)

import FxDTO (FxRates (..))
import Fx (toBase)
import HoldingDTO (HoldingKind (..), kindFromText)
import NetWorthDTO
import Tables (Asset (..), Expense (..), Valuation (..))

data Item = Item
  { kind :: HoldingKind,
    category :: Text,
    factor :: Double,
    history :: [(Day, Double)] -- ^ newest first
  }

summarize :: Text -> FxRates -> [Asset Result] -> [Valuation Result] -> [Expense Result] -> NetWorthSummary
summarize currency fx assets valuations expenses =
  NetWorthSummary
    { currency = currency,
      asOf = if null dates then Nothing else Just (last dates),
      totalAssets = round2 assetsTotal,
      totalLiabilities = round2 debtsTotal,
      totalExpenses = round2 expensesTotal,
      netWorth = round2 (assetsTotal - debtsTotal - expensesTotal),
      assetCount = length [() | i <- items, i.kind == KindAsset],
      liabilityCount = length [() | i <- items, i.kind == KindLiability],
      expenseCount = length validExpenses,
      byCategory = sortOn (Down . (.value)) (map categoryTotal (Map.elems byCat)),
      history = map point dates,
      missingRates = Set.toAscList missing,
      fx = FxInfo {asOf = fx.asOf, source = fx.source}
    }
  where
    byAsset =
      Map.fromListWith (++) [(v.assetId, [v]) | v <- valuations]

    -- (item, or the currency it lacks a rate for)
    classified = map classify assets
    classify :: Asset Result -> Either Text Item
    classify a = case toBase fx a.currency of
      Nothing -> Left a.currency
      Just f ->
        let vals = sortOn (\v -> Down (v.valuedAt, v.createdAt)) (fromMaybe [] (Map.lookup a.assetId byAsset))
            qty = if a.category == "equity" then maybe 1.0 toRealFloat a.quantity else 1.0
         in Right
              Item
                { kind = fromMaybe KindAsset (kindFromText a.kind),
                  category = a.category,
                  factor = f,
                  history = [(v.valuedAt, toRealFloat v.value * qty) | v <- vals]
                }
    items = [i | Right i <- classified]

    classifiedExpenses :: [Either Text (Day, Double)]
    classifiedExpenses =
      [ case toBase fx e.currency of
          Nothing -> Left e.currency
          Just f -> Right (e.date, toRealFloat e.amount * f)
        | e <- expenses
      ]
    validExpenses = [x | Right x <- classifiedExpenses]

    missing =
      Set.fromList ([c | Left c <- classified] ++ [c | Left c <- classifiedExpenses])

    current :: Item -> Double
    current i = maybe 0 snd (listToMaybe i.history) * i.factor
    (assetsTotal, debtsTotal) = splitSum current
    expensesTotal = sum (map snd validExpenses)

    splitSum :: (Item -> Double) -> (Double, Double)
    splitSum f =
      foldr
        (\i (a, l) -> if i.kind == KindLiability then (a, l + f i) else (a + f i, l))
        (0, 0)
        items

    byCat = Map.fromListWith (flip (++)) [(i.category, [i]) | i <- items]
    categoryTotal :: [Item] -> CategoryTotal
    categoryTotal group =
      CategoryTotal
        { kind = maybe KindAsset (.kind) (listToMaybe group),
          category = maybe "" (.category) (listToMaybe group),
          value = round2 (sum (map current group)),
          count = length group
        }

    dates :: [Day]
    dates =
      Set.toAscList . Set.fromList $
        concatMap (map fst . (.history)) items ++ map fst validExpenses

    point :: Day -> NetWorthPoint
    point d =
      let (a, l) = splitSum (\i -> valueOn d i * i.factor)
          e = sum [amt | (day, amt) <- validExpenses, day <= d]
       in NetWorthPoint
            { date = d,
              assets = round2 a,
              liabilities = round2 l,
              expenses = round2 e,
              netWorth = round2 (a - l - e)
            }

    valueOn :: Day -> Item -> Double
    valueOn d i = fromMaybe 0 (listToMaybe (mapMaybe (\(day, v) -> if day <= d then Just v else Nothing) i.history))

round2 :: Double -> Double
round2 x = fromIntegral (round (x * 100) :: Integer) / 100
