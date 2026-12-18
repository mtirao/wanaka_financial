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
import Data.Aeson (object, (.=))
import Data.Char (isAsciiUpper, isDigit)
import Data.Maybe (fromMaybe)
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as T
import Hasql.Pool (Pool)
import Rel8 (Result)
import Servant (Handler, err400, err404)

import ApiError (throwApiError, throwRateLimited, throwServiceUnavailable)
import DbRun (runDb)
import EquityInsightDTO (EquityInsightDTO)
import EquityService (AiQuotaExceeded (..), EquityEnv, EquityServiceError (..), analyzeTickersForUser)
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

throwEquityError :: EquityServiceError -> Handler a
throwEquityError (EquityQuotaError q) =
  throwRateLimited
    "AI_QUOTA_EXCEEDED"
    "You have reached your AI equity insight quota. Please try again later."
    q.retryAfterSeconds
    ( Just $
        object
          [ "retryAfterSeconds" .= q.retryAfterSeconds,
            "hourlyLimit" .= q.hourlyLimit,
            "dailyLimit" .= q.dailyLimit
          ]
    )
throwEquityError (EquityMarketDataUnavailable mRetry reason) =
  throwServiceUnavailable
    "MARKET_DATA_UNAVAILABLE"
    "Market data is temporarily unavailable. Please try again shortly."
    mRetry
    ( Just $
        object
          [ "retryAfterSeconds" .= mRetry,
            "reason" .= reason
          ]
    )

-- | @GET /api/equities/analyze/{ticker}[?ai=true]@
analyzeEquityHandler :: EquityEnv -> Text -> Text -> Maybe Bool -> Handler EquityInsightDTO
analyzeEquityHandler env owner rawTicker mAi = do
  ticker <- case normalizeTicker rawTicker of
    Left msg -> throwApiError err400 "INVALID_TICKER" msg
    Right sym -> pure sym
  liftIO (analyzeTickersForUser env owner (fromMaybe False mAi) [ticker]) >>= \case
    Left err -> throwEquityError err
    Right [] -> throwApiError err404 "EQUITY_DATA_NOT_FOUND" ("No market data returned for " <> ticker <> ".")
    Right (r : _) -> pure r

-- | @GET /api/equities/analyze/batch/default[?ai=true]@
-- Resolves tickers from the signed-in user's @category = 'equity'@ assets in Postgres.
analyzeDefaultEquitiesHandler :: EquityEnv -> Pool -> Text -> Maybe Bool -> Handler [EquityInsightDTO]
analyzeDefaultEquitiesHandler env pool owner mAi = do
  assets <- runDb "ASSET" (listEquityAssets owner pool)
  let tickers = extractEquityTickers assets
  if null tickers
    then throwApiError err404 "NO_EQUITY_HOLDINGS" "No equity holdings found for your account."
    else
      liftIO (analyzeTickersForUser env owner (fromMaybe False mAi) tickers) >>= \case
        Left err -> throwEquityError err
        Right [] -> throwApiError err404 "EQUITY_DATA_NOT_FOUND" "No market data returned for your equity holdings."
        Right xs -> pure xs
