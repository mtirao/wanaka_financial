-- | Direct HTTP client for Yahoo Finance's public v8 chart endpoint.
-- Replaces Python's @yfinance@ for fetching daily adjusted Close & Volume bars.
module YahooFinanceClient
  ( fetchYahooBars,
    parseYahooChart,
    yahooChartUrl,
  )
where

import Control.Exception (try)
import Data.Aeson (FromJSON (..), eitherDecode, withObject, (.:), (.:?))
import qualified Data.ByteString as BS
import qualified Data.ByteString.Char8 as BS8
import qualified Data.ByteString.Lazy as BL
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Network.HTTP.Client
  ( HttpException,
    Manager,
    Request (..),
    Response,
    httpLbs,
    parseRequest,
    responseBody,
    responseStatus,
    responseTimeoutMicro,
  )
import Network.HTTP.Types (hAccept, hUserAgent, statusCode)
import Network.HTTP.Types.URI (urlEncode)

import EquityIndicators (OhlcvBar (..))

yahooHosts :: [Text]
yahooHosts = ["query1.finance.yahoo.com", "query2.finance.yahoo.com"]

yahooUserAgent :: BS.ByteString
yahooUserAgent =
  "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

-- | Build the Yahoo Finance v8 chart URL with properly percent-encoded ticker/params.
yahooChartUrl :: Text -> Text -> Text -> Text -> String
yahooChartUrl host ticker period interval =
  "https://"
    <> T.unpack host
    <> "/v8/finance/chart/"
    <> encodeSeg ticker
    <> "?range="
    <> encodeSeg period
    <> "&interval="
    <> encodeSeg interval
  where
    encodeSeg = BS8.unpack . urlEncode True . TE.encodeUtf8

-- | Fetch chronological Close/Volume bars for a ticker from Yahoo Finance.
-- Falls back from @query1@ to @query2@ on transient errors.
fetchYahooBars :: Manager -> Text -> Text -> Text -> IO (Either Text [OhlcvBar])
fetchYahooBars manager ticker period interval = go yahooHosts
  where
    go [] = pure (Left ("Failed to fetch market data for " <> ticker <> "."))
    go (host : rest) = do
      res <- fetchFromHost manager host ticker period interval
      case res of
        Right bars -> pure (Right bars)
        Left err -> case rest of
          [] -> pure (Left err)
          _ -> go rest

fetchFromHost :: Manager -> Text -> Text -> Text -> Text -> IO (Either Text [OhlcvBar])
fetchFromHost manager host ticker period interval = do
  let url = yahooChartUrl host ticker period interval
  eReq <- try (parseRequest url) :: IO (Either HttpException Request)
  case eReq of
    Left _ -> pure (Left ("Invalid Yahoo Finance request URL for " <> ticker <> "."))
    Right baseReq -> do
      let req =
            baseReq
              { requestHeaders =
                  [ (hUserAgent, yahooUserAgent),
                    (hAccept, "application/json")
                  ],
                responseTimeout = responseTimeoutMicro (15 * 1000000)
              }
      eRes <- try (httpLbs req manager) :: IO (Either HttpException (Response BL.ByteString))
      case eRes of
        Left _ -> pure (Left ("Network error fetching market data for " <> ticker <> "."))
        Right resp ->
          let code = statusCode (responseStatus resp)
           in if code == 200
                then pure (parseYahooChart (responseBody resp))
                else pure (Left ("Yahoo Finance returned HTTP " <> T.pack (show code) <> " for " <> ticker <> "."))

-- ------------------------------------------------------------ JSON parsing

data YahooChartEnvelope = YahooChartEnvelope
  { chart :: YahooChartBody
  }

instance FromJSON YahooChartEnvelope where
  parseJSON = withObject "YahooChartEnvelope" $ \o ->
    YahooChartEnvelope <$> o .: "chart"

data YahooChartBody = YahooChartBody
  { result :: Maybe [YahooChartResult],
    err :: Maybe YahooChartError
  }

instance FromJSON YahooChartBody where
  parseJSON = withObject "YahooChartBody" $ \o ->
    YahooChartBody <$> o .:? "result" <*> o .:? "error"

data YahooChartError = YahooChartError
  { errCode :: Maybe Text,
    errDescription :: Maybe Text
  }

instance FromJSON YahooChartError where
  parseJSON = withObject "YahooChartError" $ \o ->
    YahooChartError <$> o .:? "code" <*> o .:? "description"

newtype YahooChartResult = YahooChartResult
  { indicators :: YahooIndicators
  }

instance FromJSON YahooChartResult where
  parseJSON = withObject "YahooChartResult" $ \o ->
    YahooChartResult <$> o .: "indicators"

data YahooIndicators = YahooIndicators
  { quote :: Maybe [YahooQuote],
    adjclose :: Maybe [YahooAdjClose]
  }

instance FromJSON YahooIndicators where
  parseJSON = withObject "YahooIndicators" $ \o ->
    YahooIndicators <$> o .:? "quote" <*> o .:? "adjclose"

data YahooQuote = YahooQuote
  { qClose :: Maybe [Maybe Double],
    qVolume :: Maybe [Maybe Double]
  }

instance FromJSON YahooQuote where
  parseJSON = withObject "YahooQuote" $ \o ->
    YahooQuote <$> o .:? "close" <*> o .:? "volume"

newtype YahooAdjClose = YahooAdjClose
  { adjCloseValues :: Maybe [Maybe Double]
  }

instance FromJSON YahooAdjClose where
  parseJSON = withObject "YahooAdjClose" $ \o ->
    YahooAdjClose <$> o .:? "adjclose"

-- | Parse a Yahoo Finance v8 chart JSON payload into chronological 'OhlcvBar's.
-- Prefers @adjclose@ per bar (matching @yfinance@ with @auto_adjust=True@) and
-- falls back to raw @close@; drops bars with missing or non-finite closes.
parseYahooChart :: BL.ByteString -> Either Text [OhlcvBar]
parseYahooChart raw =
  case eitherDecode raw :: Either String YahooChartEnvelope of
    Left parseErr -> Left ("Could not parse Yahoo Finance response: " <> T.pack parseErr)
    Right env ->
      case env.chart.err of
        Just ye ->
          let msg = fromMaybe (fromMaybe "Unknown Yahoo Finance error." ye.errCode) ye.errDescription
           in Left msg
        Nothing ->
          case env.chart.result of
            Just (firstRes : _) ->
              let inds = firstRes.indicators
                  rawCloses = maybe [] (fromMaybe [] . (.qClose)) (firstMaybe inds.quote)
                  rawVolumes = maybe [] (fromMaybe [] . (.qVolume)) (firstMaybe inds.quote)
                  adjCloses = maybe [] (fromMaybe [] . (.adjCloseValues)) (firstMaybe inds.adjclose)
                  n = max (length rawCloses) (length adjCloses)
                  bars = extractBars n adjCloses rawCloses rawVolumes
               in if null bars
                    then Left "No valid price bars returned by Yahoo Finance."
                    else Right bars
            _ -> Left "No chart data returned by Yahoo Finance."

extractBars :: Int -> [Maybe Double] -> [Maybe Double] -> [Maybe Double] -> [OhlcvBar]
extractBars n adjs closes vols = go n adjs closes vols
  where
    go 0 _ _ _ = []
    go k as cs vs =
      let (a, as') = pop as
          (c, cs') = pop cs
          (v, vs') = pop vs
          pickedClose = case a of
            Just x | isFinite x -> Just x
            _ -> case c of
              Just x | isFinite x -> Just x
              _ -> Nothing
          pickedVol = case v of
            Just x | isFinite x -> x
            _ -> 0.0
       in case pickedClose of
            Just px -> OhlcvBar {close = px, volume = pickedVol} : go (k - 1) as' cs' vs'
            Nothing -> go (k - 1) as' cs' vs'

    pop [] = (Nothing, [])
    pop (x : xs) = (x, xs)

    isFinite x = not (isNaN x || isInfinite x)

firstMaybe :: Maybe [a] -> Maybe a
firstMaybe (Just (x : _)) = Just x
firstMaybe _ = Nothing
