-- | Handlers for equity technical analysis endpoints.
-- Read-only (ungated by investor profile), scoped to the signed-in user for batch analysis.
module EquityController
  ( analyzeEquityHandler,
    analyzeDefaultEquitiesHandler,
    -- * Pure helpers (exported for unit tests)
    normalizeTicker,
    extractEquityTickers,
  )
where

import Control.Monad.IO.Class (liftIO)
import Data.Char (isAsciiUpper, isDigit)
import Data.Maybe (fromMaybe)
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as T
import Hasql.Pool (Pool)
import Rel8 (Result)
import Servant (Handler, err400, err404)

import ApiError (throwApiError)
import DbRun (runDb)
import EquityInsightDTO (EquityInsightDTO)
import EquityService (EquityEnv, analyzeTickers)
import HoldingRepo (listEquityAssets)
import Tables (Asset (..))

-- | Normalize and validate a Yahoo Finance ticker symbol (e.g. AAPL, BBVA.MC, YPFD.BA, BRK-B, ^GSPC).
normalizeTicker :: Text -> Either Text Text
normalizeTicker raw =
  let t = T.toUpper (T.strip raw)
   in if T.null t || T.length t > 20 || not (T.all isTickerChar t)
        then Left "Ticker must be 1 to 20 characters (letters, digits, '.', '-', '^', '=', '/')."
        else Right t
  where
    isTickerChar c = isAsciiUpper c || isDigit c || c `elem` (".-^=/" :: String)

-- | Extract deduplicated uppercase tickers from the user's equity assets (preserving order).
extractEquityTickers :: [Asset Result] -> [Text]
extractEquityTickers = go Set.empty
  where
    go :: Set.Set Text -> [Asset Result] -> [Text]
    go _ [] = []
    go seen (a : rest) =
      let sym = T.toUpper (T.strip a.name)
       in if T.null sym || Set.member sym seen
            then go seen rest
            else sym : go (Set.insert sym seen) rest

-- | @GET /api/equities/analyze/{ticker}[?ai=true]@
analyzeEquityHandler :: EquityEnv -> Text -> Maybe Bool -> Handler EquityInsightDTO
analyzeEquityHandler env rawTicker mAi = do
  ticker <- case normalizeTicker rawTicker of
    Left msg -> throwApiError err400 "INVALID_TICKER" msg
    Right sym -> pure sym
  results <- liftIO (analyzeTickers env (fromMaybe False mAi) [ticker])
  case results of
    [] -> throwApiError err404 "EQUITY_DATA_NOT_FOUND" ("No market data returned for " <> ticker <> ".")
    (r : _) -> pure r

-- | @GET /api/equities/analyze/batch/default[?ai=true]@
-- Resolves tickers from the signed-in user's @category = 'equity'@ assets in Postgres.
analyzeDefaultEquitiesHandler :: EquityEnv -> Pool -> Text -> Maybe Bool -> Handler [EquityInsightDTO]
analyzeDefaultEquitiesHandler env pool owner mAi = do
  assets <- runDb "ASSET" (listEquityAssets owner pool)
  let tickers = extractEquityTickers assets
  if null tickers
    then throwApiError err404 "NO_EQUITY_HOLDINGS" "No equity holdings found for your account."
    else do
      results <- liftIO (analyzeTickers env (fromMaybe False mAi) tickers)
      case results of
        [] -> throwApiError err404 "EQUITY_DATA_NOT_FOUND" "No market data returned for your equity holdings."
        xs -> pure xs
