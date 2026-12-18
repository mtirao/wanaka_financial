-- | Exchange rates and the net-worth summary (formerly computed in wanaka_bff).
module NetWorthController (fxRatesHandler, netWorthHandler) where

import Control.Monad.IO.Class (liftIO)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Hasql.Pool (Pool)
import Servant (Handler)

import DbRun (runDb)
import ExpenseRepo (listExpenses)
import FxDTO (FxRates)
import FxService (FxEnv, getFxHistory, getFxRates)
import HoldingRepo (listAssets, listValuationsOfUser)
import NetWorth (summarizeWithHistory)
import NetWorthDTO (NetWorthSummary)
import Tables (Expense (..), Valuation (..))

-- | @?base=@ defaults to USD.
fxRatesHandler :: FxEnv -> Maybe Text -> Handler FxRates
fxRatesHandler fxEnv base = liftIO (getFxRates fxEnv (fromMaybe "USD" base))

-- | @?currency=@ defaults to USD.
-- Uses persisted daily FX snapshots (with bounded historical backfill) so each
-- historical point converts using the closest rate on or before its date.
netWorthHandler :: FxEnv -> Pool -> Text -> Maybe Text -> Handler NetWorthSummary
netWorthHandler fxEnv pool owner mCurrency = do
  let currency = fromMaybe "USD" mCurrency
  assets <- runDb "ASSET" (listAssets owner Nothing pool)
  valuations <- runDb "VALUATION" (listValuationsOfUser owner pool)
  expenses <- runDb "EXPENSE" (listExpenses owner Nothing Nothing pool)
  let dates = map (.valuedAt) valuations ++ map (.date) expenses
  fxHistory <- liftIO (getFxHistory fxEnv currency dates)
  pure (summarizeWithHistory currency fxHistory assets valuations expenses)
