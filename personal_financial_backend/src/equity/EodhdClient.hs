-- | Official EODHD End-of-Day REST API market-data provider
-- (@https://eodhd.com/api/eod/{symbol}@) with HTTP 429/5xx/latency telemetry.
module EodhdClient
  ( eodhdProvider,
    eodhdSymbol,
    eodhdUrl,
    parseEodhdResponse,
  )
where

import Control.Exception (try)
import Data.Aeson (FromJSON (..), eitherDecode, withObject, (.:?))
import qualified Data.ByteString.Char8 as BS8
import qualified Data.ByteString.Lazy as BL
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Data.Time (Day, UTCTime (..), addDays, getCurrentTime)
import Data.Time.Calendar (showGregorian)
import Network.HTTP.Client
  ( HttpException,
    Manager,
    Request (..),
    Response,
    httpLbs,
    parseRequest,
    responseBody,
    responseHeaders,
    responseStatus,
    responseTimeoutMicro,
  )
import Network.HTTP.Types (hAccept, hUserAgent, statusCode)
import Network.HTTP.Types.URI (urlEncode)

import EquityIndicators (OhlcvBar (..))
import MarketDataProvider
  ( MarketDataError (..),
    MarketDataErrorKind (..),
    MarketDataEvent (..),
    MarketDataMetrics,
    MarketDataProvider (..),
    MarketDataProviderId (..),
    errorReasonTag,
    formatMarketDataLog,
    measureLatencyMs,
    parseRetryAfterHeader,
    recordMarketDataEvent,
  )

eodhdHost :: Text
eodhdHost = "eodhd.com"

-- | Normalize Yahoo-style tickers for EODHD: bare US tickers (e.g. @AAPL@) get
-- the @.US@ suffix; tickers that already carry an exchange suffix (e.g. @BBVA.MC@,
-- @YPFD.BA@) or index prefix (@^GSPC@) are preserved.
eodhdSymbol :: Text -> Text
eodhdSymbol raw =
  let sym = T.toUpper (T.strip raw)
   in if "." `T.isInfixOf` sym || "^" `T.isPrefixOf` sym
        then sym
        else sym <> ".US"

-- | Build the EODHD EOD URL anchored at @today@ for the requested @period@ and @interval@.
eodhdUrl :: Day -> Text -> Text -> Text -> Text -> String
eodhdUrl today apiKey ticker period interval =
  let fromDay = addDays (negate (periodLookbackDays period)) today
   in "https://"
        <> T.unpack eodhdHost
        <> "/api/eod/"
        <> encodeParam (eodhdSymbol ticker)
        <> "?api_token="
        <> encodeParam apiKey
        <> "&fmt=json&order=a&period="
        <> mapPeriod interval
        <> "&from="
        <> showGregorian fromDay
  where
    encodeParam = BS8.unpack . urlEncode True . TE.encodeUtf8

mapPeriod :: Text -> String
mapPeriod raw = case T.toLower (T.strip raw) of
  "1wk" -> "w"
  "1w" -> "w"
  "1mo" -> "m"
  _ -> "d"

periodLookbackDays :: Text -> Integer
periodLookbackDays raw = case T.toLower (T.strip raw) of
  "1mo" -> 35
  "3mo" -> 95
  "6mo" -> 190
  "1y" -> 370
  "2y" -> 740
  "5y" -> 1835
  _ -> 210

-- | Construct an instrumented EODHD 'MarketDataProvider'.
-- Returns 'MarketDataNotConfigured' without making network requests if the API key is absent.
eodhdProvider ::
  Manager ->
  MarketDataMetrics ->
  (Text -> IO ()) ->
  IO (Maybe Text) ->
  MarketDataProvider
eodhdProvider manager metrics logFn lookupKey =
  MarketDataProvider
    { providerId = ProviderEodhd,
      providerLabel = "eodhd",
      fetchBars = fetchEodhdBars manager metrics logFn lookupKey
    }

fetchEodhdBars ::
  Manager ->
  MarketDataMetrics ->
  (Text -> IO ()) ->
  IO (Maybe Text) ->
  Text ->
  Text ->
  Text ->
  IO (Either MarketDataError [OhlcvBar])
fetchEodhdBars manager metrics logFn lookupKey ticker period interval = do
  mKey <- lookupKey
  case mKey of
    Nothing ->
      pure . Left $
        MarketDataError "eodhd" MarketDataNotConfigured "EODHD API key is not configured."
    Just apiKey -> do
      today <- utctDay <$> getCurrentTime
      let url = eodhdUrl today apiKey ticker period interval
      eReq <- try (parseRequest url) :: IO (Either HttpException Request)
      case eReq of
        Left _ ->
          pure . Left $
            MarketDataError "eodhd" MarketDataParseError ("Invalid EODHD URL for " <> ticker <> ".")
        Right baseReq -> do
          let req =
                baseReq
                  { requestHeaders =
                      [ (hAccept, "application/json"),
                        (hUserAgent, "wanaka-personal-financial/0.1")
                      ],
                    responseTimeout = responseTimeoutMicro (15 * 1000000)
                  }
          tStart <- getCurrentTime
          eRes <- try (httpLbs req manager) :: IO (Either HttpException (Response BL.ByteString))
          tEnd <- getCurrentTime
          let latencyMs = measureLatencyMs tStart tEnd
          case eRes of
            Left _ -> do
              let ev = MarketDataEvent "eodhd" eodhdHost ticker Nothing latencyMs "network_error"
              stats <- recordMarketDataEvent tEnd metrics ev
              logFn (formatMarketDataLog ev stats)
              pure . Left $
                MarketDataError "eodhd" MarketDataNetworkError ("Network error fetching EODHD for " <> ticker <> ".")
            Right resp -> do
              let code = statusCode (responseStatus resp)
                  hdrs = responseHeaders resp
              if code == 200
                then case parseEodhdResponse (responseBody resp) of
                  Right bars -> do
                    let ev = MarketDataEvent "eodhd" eodhdHost ticker (Just 200) latencyMs "ok"
                    stats <- recordMarketDataEvent tEnd metrics ev
                    logFn (formatMarketDataLog ev stats)
                    pure (Right bars)
                  Left err -> do
                    let ev = MarketDataEvent "eodhd" eodhdHost ticker (Just 200) latencyMs (errorReasonTag err.errorKind)
                    stats <- recordMarketDataEvent tEnd metrics ev
                    logFn (formatMarketDataLog ev stats)
                    pure (Left err)
                else do
                  let kind
                        | code == 429 = MarketDataRateLimited (parseRetryAfterHeader hdrs)
                        | code == 404 = MarketDataNotFound
                        | otherwise = MarketDataUpstreamError code
                      ev = MarketDataEvent "eodhd" eodhdHost ticker (Just code) latencyMs (errorReasonTag kind)
                  stats <- recordMarketDataEvent tEnd metrics ev
                  logFn (formatMarketDataLog ev stats)
                  pure . Left $
                    MarketDataError
                      "eodhd"
                      kind
                      ("EODHD returned HTTP " <> T.pack (show code) <> " for " <> ticker <> ".")

-- ------------------------------------------------------------ JSON parsing

data EodhdRow = EodhdRow
  { eodClose :: Maybe Double,
    eodAdjClose :: Maybe Double,
    eodVolume :: Maybe Double
  }

instance FromJSON EodhdRow where
  parseJSON = withObject "EodhdRow" $ \o ->
    EodhdRow
      <$> o .:? "close"
      <*> o .:? "adjusted_close"
      <*> o .:? "volume"

-- | Parse an EODHD JSON array into chronological 'OhlcvBar's, preferring
-- @adjusted_close@ over raw @close@ (matching Yahoo Finance).
parseEodhdResponse :: BL.ByteString -> Either MarketDataError [OhlcvBar]
parseEodhdResponse raw =
  case eitherDecode raw :: Either String [EodhdRow] of
    Left parseErr ->
      Left (MarketDataError "eodhd" MarketDataParseError ("Could not parse EODHD response: " <> T.pack parseErr))
    Right rows ->
      let bars = mapMaybe rowToBar rows
       in if null bars
            then Left (MarketDataError "eodhd" MarketDataNotFound "No valid price bars returned by EODHD.")
            else Right bars

rowToBar :: EodhdRow -> Maybe OhlcvBar
rowToBar row =
  let pickedClose = case row.eodAdjClose of
        Just x | isFinite x -> Just x
        _ -> case row.eodClose of
          Just x | isFinite x -> Just x
          _ -> Nothing
      pickedVol = case row.eodVolume of
        Just v | isFinite v -> v
        _ -> 0.0
   in (\px -> OhlcvBar {close = px, volume = pickedVol}) <$> pickedClose
  where
    isFinite x = not (isNaN x || isInfinite x)
