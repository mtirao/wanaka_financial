module NetWorthSpec (spec) where

import qualified Data.Map.Strict as Map
import Data.Scientific (Scientific)
import Data.Text (Text)
import Data.Time (Day, UTCTime (..), fromGregorian)
import Data.UUID (UUID)
import qualified Data.UUID as UUID
import Rel8 (Result)
import Test.Hspec

import Fx (ratesFor, sampleSource)
import FxDTO (FxRates (..))
import HoldingDTO (HoldingKind (..))
import NetWorth (summarize)
import NetWorthDTO
import Tables (Asset (..), Expense (..), Valuation (..))

mkUuid :: Int -> UUID
mkUuid n = UUID.fromWords 0 0 0 (fromIntegral n)

mkTime :: Day -> Int -> UTCTime
mkTime d secs = UTCTime d (fromIntegral secs)

mkAsset :: Int -> Text -> Text -> Text -> Day -> Asset Result
mkAsset n kind cat curr d =
  Asset
    { assetId = mkUuid n,
      userId = "user-1",
      kind = kind,
      name = "Item " <> cat,
      category = cat,
      currency = curr,
      notes = Nothing,
      quantity = Nothing,
      createdAt = mkTime d 0,
      updatedAt = mkTime d 0
    }

mkVal :: Int -> Int -> Scientific -> Day -> Int -> Valuation Result
mkVal vid aid val d secs =
  Valuation
    { valuationId = mkUuid vid,
      assetId = mkUuid aid,
      value = val,
      valuedAt = d,
      note = Nothing,
      createdAt = mkTime d secs
    }

mkExpense :: Int -> Scientific -> Text -> Day -> Expense Result
mkExpense eid amt curr d =
  Expense
    { expenseId = mkUuid eid,
      userId = "user-1",
      date = d,
      spentTime = Nothing,
      amount = amt,
      currency = curr,
      category = "groceries",
      description = Nothing,
      createdAt = mkTime d 0,
      updatedAt = mkTime d 0
    }

spec :: Spec
spec = describe "NetWorth.summarize" $ do
  let today = fromGregorian 2026 12 6
      d1 = fromGregorian 2026 1 10
      d2 = fromGregorian 2026 2 10
      d3 = fromGregorian 2026 3 10
      usdFx = ratesFor "USD" today

  it "returns empty zeros and Nothing asOf when there are no assets, valuations, or expenses" $ do
    let s = summarize "USD" usdFx [] [] []
    s.currency `shouldBe` "USD"
    s.asOf `shouldBe` Nothing
    s.totalAssets `shouldBe` 0
    s.totalLiabilities `shouldBe` 0
    s.totalExpenses `shouldBe` 0
    s.netWorth `shouldBe` 0
    s.assetCount `shouldBe` 0
    s.liabilityCount `shouldBe` 0
    s.expenseCount `shouldBe` 0
    s.byCategory `shouldBe` []
    s.history `shouldBe` []
    s.missingRates `shouldBe` []
    s.fx `shouldBe` FxInfo {asOf = today, source = sampleSource}

  it "computes totals, net worth (including negative), and counts across assets and liabilities" $ do
    let a1 = mkAsset 1 "asset" "cash" "USD" d1
        l1 = mkAsset 2 "liability" "mortgage" "USD" d1
        vals =
          [ mkVal 10 1 5000 d1 0,
            mkVal 11 2 12000 d1 0
          ]
        s = summarize "USD" usdFx [a1, l1] vals []
    s.asOf `shouldBe` Just d1
    s.totalAssets `shouldBe` 5000
    s.totalLiabilities `shouldBe` 12000
    s.totalExpenses `shouldBe` 0
    s.netWorth `shouldBe` (-7000)
    s.assetCount `shouldBe` 1
    s.liabilityCount `shouldBe` 1
    s.expenseCount `shouldBe` 0
    s.missingRates `shouldBe` []

  it "uses the latest valuedAt (not list order) and breaks ties with latest createdAt" $ do
    let a1 = mkAsset 1 "asset" "equity" "USD" d1
        vals =
          [ mkVal 10 1 100 d1 0,
            mkVal 11 1 300 d2 10,
            mkVal 12 1 350 d2 20, -- same day, later createdAt wins
            mkVal 13 1 200 d1 50
          ]
        s = summarize "USD" usdFx [a1] vals []
    s.asOf `shouldBe` Just d2
    s.totalAssets `shouldBe` 350
    s.history
      `shouldBe` [ NetWorthPoint {date = d1, assets = 200, liabilities = 0, expenses = 0, netWorth = 200},
                   NetWorthPoint {date = d2, assets = 350, liabilities = 0, expenses = 0, netWorth = 350}
                 ]

  it "carries forward values in history and treats items as 0 before their first valuation" $ do
    let a1 = mkAsset 1 "asset" "cash" "USD" d1
        a2 = mkAsset 2 "asset" "equity" "USD" d2
        l1 = mkAsset 3 "liability" "credit_card" "USD" d2
        vals =
          [ mkVal 10 1 1000 d1 0,
            mkVal 11 1 1500 d3 0,
            mkVal 12 2 2000 d2 0,
            mkVal 13 3 500 d2 0
          ]
        s = summarize "USD" usdFx [a1, a2, l1] vals []
    s.asOf `shouldBe` Just d3
    s.totalAssets `shouldBe` 3500
    s.totalLiabilities `shouldBe` 500
    s.totalExpenses `shouldBe` 0
    s.netWorth `shouldBe` 3000
    s.history
      `shouldBe` [ NetWorthPoint {date = d1, assets = 1000, liabilities = 0, expenses = 0, netWorth = 1000},
                   NetWorthPoint {date = d2, assets = 3000, liabilities = 500, expenses = 0, netWorth = 2500},
                   NetWorthPoint {date = d3, assets = 3500, liabilities = 500, expenses = 0, netWorth = 3000}
                 ]

  it "subtracts total expenses along with debts (assets - debts - expenses = netWorth) and accumulates them in history" $ do
    let a1 = mkAsset 1 "asset" "cash" "USD" d1
        l1 = mkAsset 2 "liability" "credit_card" "USD" d1
        vals =
          [ mkVal 10 1 5000 d1 0,
            mkVal 11 2 1000 d1 0,
            mkVal 12 1 5500 d3 0
          ]
        exps =
          [ mkExpense 20 200 "USD" d1,
            mkExpense 21 300 "USD" d2,
            mkExpense 22 50.5 "USD" d3
          ]
        s = summarize "USD" usdFx [a1, l1] vals exps
    s.asOf `shouldBe` Just d3
    s.totalAssets `shouldBe` 5500
    s.totalLiabilities `shouldBe` 1000
    s.totalExpenses `shouldBe` 550.5
    s.netWorth `shouldBe` 3949.5
    s.assetCount `shouldBe` 1
    s.liabilityCount `shouldBe` 1
    s.expenseCount `shouldBe` 3
    s.history
      `shouldBe` [ NetWorthPoint {date = d1, assets = 5000, liabilities = 1000, expenses = 200, netWorth = 3800},
                   NetWorthPoint {date = d2, assets = 5000, liabilities = 1000, expenses = 500, netWorth = 3500},
                   NetWorthPoint {date = d3, assets = 5500, liabilities = 1000, expenses = 550.5, netWorth = 3949.5}
                 ]

  it "supports expenses-only summaries, converts expense currencies, and flags missing expense FX rates" $ do
    let fx =
          FxRates
            { base = "USD",
              asOf = today,
              source = "test",
              rates = Map.fromList [("USD", 1.0), ("EUR", 0.9)]
            }
        exps =
          [ mkExpense 20 90 "EUR" d1, -- 100 USD
            mkExpense 21 25 "ZZZ" d2 -- missing FX rate
          ]
        s = summarize "USD" fx [] [] exps
    s.asOf `shouldBe` Just d1
    s.totalAssets `shouldBe` 0
    s.totalLiabilities `shouldBe` 0
    s.totalExpenses `shouldBe` 100
    s.netWorth `shouldBe` (-100)
    s.expenseCount `shouldBe` 1
    s.missingRates `shouldBe` ["ZZZ"]
    s.history `shouldBe` [NetWorthPoint {date = d1, assets = 0, liabilities = 0, expenses = 100, netWorth = (-100)}]

  it "converts foreign currencies and rounds totals to 2 decimal places" $ do
    let fx =
          FxRates
            { base = "USD",
              asOf = today,
              source = "test",
              rates = Map.fromList [("USD", 1.0), ("EUR", 0.9), ("JPY", 150.0)]
            }
        a1 = mkAsset 1 "asset" "bank_account" "EUR" d1 -- 90 EUR -> 100.00 USD
        a2 = mkAsset 2 "asset" "cash" "JPY" d1 -- 100 JPY -> 0.6666... -> 0.67 USD
        vals = [mkVal 10 1 90 d1 0, mkVal 11 2 100 d1 0]
        s = summarize "USD" fx [a1, a2] vals []
    s.totalAssets `shouldBe` 100.67
    s.netWorth `shouldBe` 100.67

  it "excludes items with missing FX rates and lists deduplicated sorted missingRates" $ do
    let a1 = mkAsset 1 "asset" "cash" "USD" d1
        a2 = mkAsset 2 "asset" "crypto" "ZZZ" d2
        a3 = mkAsset 3 "liability" "personal_loan" "AAA" d3
        a4 = mkAsset 4 "asset" "cash" "ZZZ" d3
        vals =
          [ mkVal 10 1 500 d1 0,
            mkVal 11 2 9999 d2 0,
            mkVal 12 3 8888 d3 0,
            mkVal 13 4 7777 d3 0
          ]
        s = summarize "USD" usdFx [a1, a2, a3, a4] vals []
    s.totalAssets `shouldBe` 500
    s.totalLiabilities `shouldBe` 0
    s.assetCount `shouldBe` 1
    s.liabilityCount `shouldBe` 0
    s.asOf `shouldBe` Just d1
    s.history `shouldBe` [NetWorthPoint {date = d1, assets = 500, liabilities = 0, expenses = 0, netWorth = 500}]
    s.missingRates `shouldBe` ["AAA", "ZZZ"]

  it "aggregates byCategory and sorts descending by value" $ do
    let a1 = mkAsset 1 "asset" "cash" "USD" d1
        a2 = mkAsset 2 "asset" "cash" "USD" d1
        a3 = mkAsset 3 "asset" "real_estate" "USD" d1
        l1 = mkAsset 4 "liability" "mortgage" "USD" d1
        vals =
          [ mkVal 10 1 1000 d1 0,
            mkVal 11 2 2500 d1 0,
            mkVal 12 3 100000 d1 0,
            mkVal 13 4 50000 d1 0
          ]
        s = summarize "USD" usdFx [a1, a2, a3, l1] vals []
    s.byCategory
      `shouldBe` [ CategoryTotal {kind = KindAsset, category = "real_estate", value = 100000, count = 1},
                   CategoryTotal {kind = KindLiability, category = "mortgage", value = 50000, count = 1},
                   CategoryTotal {kind = KindAsset, category = "cash", value = 3500, count = 2}
                 ]

  it "handles an asset with no valuations and falls back to KindAsset for unknown kind text" $ do
    let a1 = mkAsset 1 "unexpected_kind" "other" "USD" d1
        s = summarize "USD" usdFx [a1] [] []
    s.assetCount `shouldBe` 1
    s.liabilityCount `shouldBe` 0
    s.totalAssets `shouldBe` 0
    s.asOf `shouldBe` Nothing
    s.history `shouldBe` []
    s.byCategory `shouldBe` [CategoryTotal {kind = KindAsset, category = "other", value = 0, count = 1}]

  it "multiplies equity valuations by quantity in totals, category breakdown, and history" $ do
    let eq =
          Asset
            { assetId = mkUuid 1,
              userId = "user-1",
              kind = "asset",
              name = "AAPL",
              category = "equity",
              currency = "USD",
              notes = Nothing,
              quantity = Just 10,
              createdAt = mkTime d1 0,
              updatedAt = mkTime d1 0
            }
        cash = mkAsset 2 "asset" "cash" "USD" d1
        vals =
          [ mkVal 10 1 150.25 d1 0,
            mkVal 11 1 195.50 d2 0,
            mkVal 12 2 500 d1 0
          ]
        s = summarize "USD" usdFx [eq, cash] vals []
    s.totalAssets `shouldBe` 2455.0
    s.netWorth `shouldBe` 2455.0
    s.byCategory
      `shouldBe` [ CategoryTotal {kind = KindAsset, category = "equity", value = 1955.0, count = 1},
                   CategoryTotal {kind = KindAsset, category = "cash", value = 500.0, count = 1}
                 ]
    s.history
      `shouldBe` [ NetWorthPoint {date = d1, assets = 2002.5, liabilities = 0, expenses = 0, netWorth = 2002.5},
                   NetWorthPoint {date = d2, assets = 2455.0, liabilities = 0, expenses = 0, netWorth = 2455.0}
                 ]
