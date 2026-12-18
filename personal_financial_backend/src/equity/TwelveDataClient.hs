-- | Official Twelve Data REST API market-data provider
-- (@https://api.twelvedata.com/time_series@) with HTTP 429/5xx/latency telemetry.
module TwelveDataClient
  ( twelveDataProvider,
    twelveDataUrl,
    parseTwelveDataResponse,
  )
where

import Control.Exception (try)
import Data.Aeson (FromJSON (..), Value (..), eitherDecode, withObject, (.:?))
import qualified Data.ByteString.Char8 as BS8
import qualified Data.ByteString.Lazy as BL
import Data.Maybe (fromMaybe, mapMaybe)
import Data.Scientific (toRealFloat)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Data.Time (getCurrentTime)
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
import Text.Read (readMaybe)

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

twelveDataHost :: Text
twelveDataHost = "api.twelvedata.com"

-- | Build the Twelve Data time_series URL.
twelveDataUrl :: Text -> Text -> Text -> Text -> String
twelveDataUrl apiKey ticker period interval =
  "https://"
    <> T.unpack twelveDataHost
    <> "/time_series?symbol="
    <> encodeParam ticker
    <> "&interval="
    <> encodeParam (mapInterval interval)
    <> "&outputsize="
    <> show (periodOutputSize period)
    <> "&order=ASC&apikey="
    <> encodeParam apiKey
  where
    encodeParam = BS8.unpack . urlEncode True . TE.encodeUtf8

mapInterval :: Text -> Text
mapInterval raw = case T.toLower (T.strip raw) of
  "1d" -> "1day"
  "1wk" -> "1week"
  "1w" -> "1week"
  "1mo" -> "1month"
  other -> other

periodOutputSize :: Text -> Int
periodOutputSize raw = case T.toLower (T.strip raw) of
  "1mo" -> 30
  "3mo" -> 70
  "6mo" -> 140
  "1y" -> 265
  "2y" -> 530
  "5y" -> 1300
  _ -> 180

-- | Construct an instrumented Twelve Data 'MarketDataProvider'.
-- Returns 'MarketDataNotConfigured' without making network requests if the API key is absent.
twelveDataProvider ::
  Manager ->
  MarketDataMetrics ->
  (Text -> IO ()) ->
  IO (Maybe Text) ->
  MarketDataProvider
twelveDataProvider manager metrics logFn lookupKey =
  MarketDataProvider
    { providerId = ProviderTwelveData,
      providerLabel = "twelvedata",
      fetchBars = fetchTwelveDataBars manager metrics logFn lookupKey
    }

fetchTwelveDataBars ::
  Manager ->
  MarketDataMetrics ->
  (Text -> IO ()) ->
  IO (Maybe Text) ->
  Text ->
  Text ->
  Text ->
  IO (Either MarketDataError [OhlcvBar])
fetchTwelveDataBars manager metrics logFn lookupKey ticker period interval = do
  mKey <- lookupKey
  case mKey of
    Nothing ->
      pure . Left $
        MarketDataError "twelvedata" MarketDataNotConfigured "Twelve Data API key is not configured."
    Just apiKey -> do
      let url = twelveDataUrl apiKey ticker period interval
      eReq <- try (parseRequest url) :: IO (Either HttpException Request)
      case eReq of
        Left _ ->
          pure . Left $
            MarketDataError "twelvedata" MarketDataParseError ("Invalid Twelve Data URL for " <> ticker <> ".")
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
              let ev = MarketDataEvent "twelvedata" twelveDataHost ticker Nothing latencyMs "network_error"
              stats <- recordMarketDataEvent tEnd metrics ev
              logFn (formatMarketDataLog ev stats)
              pure . Left $
                MarketDataError "twelvedata" MarketDataNetworkError ("Network error fetching Twelve Data for " <> ticker <> ".")
            Right resp -> do
              let code = statusCode (responseStatus resp)
                  hdrs = responseHeaders resp
              if code == 200
                then case parseTwelveDataResponse (responseBody resp) of
                  Right bars -> do
                    let ev = MarketDataEvent "twelvedata" twelveDataHost ticker (Just 200) latencyMs "ok"
                    stats <- recordMarketDataEvent tEnd metrics ev
                    logFn (formatMarketDataLog ev stats)
                    pure (Right bars)
                  Left err -> do
                    let evCode = case err.errorKind of
                          MarketDataRateLimited _ -> Just 429
                          MarketDataNotFound -> Just 404
                          _ -> Just 200
                        ev = MarketDataEvent "twelvedata" twelveDataHost ticker evCode latencyMs (errorReasonTag err.errorKind)
                    stats <- recordMarketDataEvent tEnd metrics ev
                    logFn (formatMarketDataLog ev stats)
                    pure (Left err)
                else do
                  let kind
                        | code == 429 = MarketDataRateLimited (parseRetryAfterHeader hdrs)
                        | code == 404 = MarketDataNotFound
                        | otherwise = MarketDataUpstreamError code
                      ev = MarketDataEvent "twelvedata" twelveDataHost ticker (Just code) latencyMs (errorReasonTag kind)
                  stats <- recordMarketDataEvent tEnd metrics ev
                  logFn (formatMarketDataLog ev stats)
                  pure . Left $
                    MarketDataError
                      "twelvedata"
                      kind
                      ("Twelve Data returned HTTP " <> T.pack (show code) <> " for " <> ticker <> ".")

-- ------------------------------------------------------------ JSON parsing

data TwelveDataEnvelope = TwelveDataEnvelope
  { tdStatus :: Maybe Text,
    tdCode :: Maybe Int,
    tdMessage :: Maybe Text,
    tdValues :: Maybe [TwelveDataRow]
  }

instance FromJSON TwelveDataEnvelope where
  parseJSON = withObject "TwelveDataEnvelope" $ \o ->
    TwelveDataEnvelope
      <$> o .:? "status"
      <*> o .:? "code"
      <*> o .:? "message"
      <*> o .:? "values"

data TwelveDataRow = TwelveDataRow
  { tdClose :: Maybe Value,
    tdVolume :: Maybe Value
  }

instance FromJSON TwelveDataRow where
  parseJSON = withObject "TwelveDataRow" $ \o ->
    TwelveDataRow <$> o .:? "close" <*> o .:? "volume"

parseTwelveDataResponse :: BL.ByteString -> Either MarketDataError [OhlcvBar]
parseTwelveDataResponse raw =
  case eitherDecode raw :: Either String TwelveDataEnvelope of
    Left parseErr ->
      Left (MarketDataError "twelvedata" MarketDataParseError ("Could not parse Twelve Data response: " <> T.pack parseErr))
    Right env ->
      case T.toLower <$> env.tdStatus of
        Just "error" ->
          let msg = fromMaybe "Twelve Data returned an error." env.tdMessage
              kind = classifyTwelveDataError env.tdCode msg
           in Left (MarketDataError "twelvedata" kind msg)
        _ ->
          let rows = fromMaybe [] env.tdValues
              bars = mapMaybe rowToBar rows
           in if null bars
                then Left (MarketDataError "twelvedata" MarketDataNotFound "No valid price bars returned by Twelve Data.")
                else Right bars

classifyTwelveDataError :: Maybe Int -> Text -> MarketDataErrorKind
classifyTwelveDataError mCode msg =
  let low = T.toLower msg
   in case mCode of
        Just 429 -> MarketDataRateLimited Nothing
        Just 404 -> MarketDataNotFound
        Just c | c >= 500 -> MarketDataUpstreamError c
        _
          | "api credits" `T.isInfixOf` low || "rate limit" `T.isInfixOf` low ->
              MarketDataRateLimited Nothing
          | "not found" `T.isInfixOf` low || "invalid" `T.isInfixOf` low || "symbol" `T.isInfixOf` low ->
              MarketDataNotFound
          | otherwise -> MarketDataUpstreamError (fromMaybe 502 mCode)

rowToBar :: TwelveDataRow -> Maybe OhlcvBar
rowToBar row = do
  px <- row.tdClose >>= parseFlexDouble
  if isNaN px || isInfinite px
    then Nothing
    else
      let vol = maybe 0.0 (\v -> if isNaN v || isInfinite v then 0.0 else v) (row.tdVolume >>= parseFlexDouble)
       in Just OhlcvBar {close = px, volume = vol}

parseFlexDouble :: Value -> Maybe Double
parseFlexDouble (Number s) = Just (toRealFloat s)
parseFlexDouble (String t) = readMaybe (T.unpack (T.strip t))
parseFlexDouble _ = Nothing
