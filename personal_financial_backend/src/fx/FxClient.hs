-- | HTTP clients and JSON parsers for live USD-anchored exchange-rate providers.
-- Uses the shared TLS 'Manager' (no extra dependencies) and supports automatic
-- multi-provider fallback covering 160+ ISO currencies (including ARS, BRL, MXN).
module FxClient
  ( FxProvider (..),
    parseFxProvider,
    fetchFxSnapshot,
    fetchHistoricalFxSnapshot,
    -- * Historical URL builders & pure JSON parsers (exported for unit tests)
    currencyApiHistoricalUrl,
    currencyApiMirrorHistoricalUrl,
    frankfurterHistoricalUrl,
    historicalProviderUrls,
    parseExchangeRateApi,
    parseCurrencyApi,
    parseFrankfurterApi,
    parseAnyFxPayload,
  )
where

import Control.Exception (try)
import Data.Aeson (FromJSON (..), Value (..), eitherDecode, withObject, (.:), (.:?))
import qualified Data.ByteString as BS
import qualified Data.ByteString.Lazy as BL
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as Map
import Data.Maybe (fromMaybe, mapMaybe)
import Data.Scientific (toRealFloat)
import Data.Text (Text)
import qualified Data.Text as T
import Data.Time (Day, getCurrentTime, utctDay)
import Data.Time.Calendar (showGregorian)
import Data.Time.Clock.POSIX (posixSecondsToUTCTime)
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

import Fx (FxSnapshot (..), sanitizePerUsdRates)

data FxProvider
  = FxProviderAuto
  | FxProviderExchangeRate
  | FxProviderCurrencyApi
  | FxProviderFrankfurter
  | FxProviderCustom Text
  | FxProviderStatic
  deriving stock (Eq, Show)

-- | Parse @fx.provider@ and optional @fx.provider_url@ into an 'FxProvider'.
-- Setting a non-empty @provider_url@ with @auto@ or @custom@ selects 'FxProviderCustom'.
parseFxProvider :: Text -> Maybe Text -> FxProvider
parseFxProvider rawName mRawUrl =
  let name = T.toLower (T.strip rawName)
      mUrl = case mRawUrl of
        Just u ->
          let s = T.strip u
           in if T.null s then Nothing else Just s
        Nothing -> Nothing
   in case name of
        "static" -> FxProviderStatic
        "exchangerate-api" -> FxProviderExchangeRate
        "er-api" -> FxProviderExchangeRate
        "currency-api" -> FxProviderCurrencyApi
        "frankfurter" -> FxProviderFrankfurter
        "ecb" -> FxProviderFrankfurter
        "custom" -> maybe FxProviderAuto FxProviderCustom mUrl
        _ -> maybe FxProviderAuto FxProviderCustom mUrl

fxUserAgent :: BS.ByteString
fxUserAgent = "wanaka-personal-financial/0.1 (+https://github.com/wanaka)"

exchangeRateApiUrl :: String
exchangeRateApiUrl = "https://open.er-api.com/v6/latest/USD"

currencyApiPrimaryUrl :: String
currencyApiPrimaryUrl = "https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/usd.json"

currencyApiMirrorUrl :: String
currencyApiMirrorUrl = "https://latest.currency-api.pages.dev/v1/currencies/usd.json"

frankfurterApiUrl :: String
frankfurterApiUrl = "https://api.frankfurter.dev/v1/latest?base=USD"

currencyApiHistoricalUrl :: Day -> String
currencyApiHistoricalUrl d =
  "https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@" <> showGregorian d <> "/v1/currencies/usd.json"

currencyApiMirrorHistoricalUrl :: Day -> String
currencyApiMirrorHistoricalUrl d =
  "https://" <> showGregorian d <> ".currency-api.pages.dev/v1/currencies/usd.json"

frankfurterHistoricalUrl :: Day -> String
frankfurterHistoricalUrl d =
  "https://api.frankfurter.dev/v1/" <> showGregorian d <> "?base=USD"

type ProviderStep = (String, Text, Day -> BL.ByteString -> Either Text FxSnapshot)

providerChain :: FxProvider -> [ProviderStep]
providerChain = \case
  FxProviderAuto ->
    [ (exchangeRateApiUrl, "ExchangeRate-API", parseExchangeRateApi),
      (currencyApiPrimaryUrl, "Currency API (jsDelivr)", \d -> parseCurrencyApi d "Currency API (jsDelivr)"),
      (currencyApiMirrorUrl, "Currency API (Cloudflare)", \d -> parseCurrencyApi d "Currency API (Cloudflare)"),
      (frankfurterApiUrl, "ECB (Frankfurter)", parseFrankfurterApi)
    ]
  FxProviderExchangeRate ->
    [(exchangeRateApiUrl, "ExchangeRate-API", parseExchangeRateApi)]
  FxProviderCurrencyApi ->
    [ (currencyApiPrimaryUrl, "Currency API (jsDelivr)", \d -> parseCurrencyApi d "Currency API (jsDelivr)"),
      (currencyApiMirrorUrl, "Currency API (Cloudflare)", \d -> parseCurrencyApi d "Currency API (Cloudflare)")
    ]
  FxProviderFrankfurter ->
    [(frankfurterApiUrl, "ECB (Frankfurter)", parseFrankfurterApi)]
  FxProviderCustom url ->
    [(T.unpack url, "Custom FX provider", \d -> parseAnyFxPayload d "Custom FX provider")]
  FxProviderStatic ->
    []

-- | Fetch a fresh USD-anchored 'FxSnapshot' using the configured provider chain.
fetchFxSnapshot :: Manager -> Int -> FxProvider -> IO (Either Text FxSnapshot)
fetchFxSnapshot manager timeoutSecs provider = do
  today <- utctDay <$> getCurrentTime
  runProviderChain manager timeoutSecs today (providerChain provider)

historicalProviderChain :: FxProvider -> Day -> [ProviderStep]
historicalProviderChain provider day =
  case provider of
    FxProviderStatic ->
      []
    FxProviderCurrencyApi ->
      [ (currencyApiHistoricalUrl day, "Currency API (jsDelivr)", \d -> parseCurrencyApi d "Currency API (jsDelivr)"),
        (currencyApiMirrorHistoricalUrl day, "Currency API (Cloudflare)", \d -> parseCurrencyApi d "Currency API (Cloudflare)")
      ]
    FxProviderFrankfurter ->
      [(frankfurterHistoricalUrl day, "ECB (Frankfurter)", parseFrankfurterApi)]
    -- Auto, ExchangeRate-API (latest-only free tier), and custom latest-rate URLs
    -- all fall back to free historical feeds (Currency API -> Frankfurter/ECB).
    _ ->
      [ (currencyApiHistoricalUrl day, "Currency API (jsDelivr)", \d -> parseCurrencyApi d "Currency API (jsDelivr)"),
        (currencyApiMirrorHistoricalUrl day, "Currency API (Cloudflare)", \d -> parseCurrencyApi d "Currency API (Cloudflare)"),
        (frankfurterHistoricalUrl day, "ECB (Frankfurter)", parseFrankfurterApi)
      ]

-- | Historical provider URLs that will be queried for @provider@ on @day@.
historicalProviderUrls :: FxProvider -> Day -> [String]
historicalProviderUrls provider day = [url | (url, _, _) <- historicalProviderChain provider day]

-- | Fetch a historical USD-anchored 'FxSnapshot' for a specific calendar date.
-- Open ExchangeRate-API only provides latest rates, so historical dates use
-- Currency API (back to 2024-03-02, 200+ currencies incl. ARS) with fallback to
-- Frankfurter/ECB (back to 1999).
fetchHistoricalFxSnapshot :: Manager -> Int -> FxProvider -> Day -> IO (Either Text FxSnapshot)
fetchHistoricalFxSnapshot manager timeoutSecs provider day =
  runProviderChain manager timeoutSecs day (historicalProviderChain provider day)

runProviderChain :: Manager -> Int -> Day -> [ProviderStep] -> IO (Either Text FxSnapshot)
runProviderChain manager timeoutSecs defaultDay steps = go [] steps
  where
    timeoutMicros = max 1 timeoutSecs * 1000000

    go errs [] =
      pure . Left $
        if null errs
          then "No FX provider configured for this request."
          else "All FX providers failed: " <> T.intercalate "; " (reverse errs)
    go errs ((url, label, parser) : rest) = do
      res <- fetchUrl manager timeoutMicros url label (parser defaultDay)
      case res of
        Right snap -> pure (Right snap)
        Left err -> go (err : errs) rest

fetchUrl ::
  Manager ->
  Int ->
  String ->
  Text ->
  (BL.ByteString -> Either Text FxSnapshot) ->
  IO (Either Text FxSnapshot)
fetchUrl manager timeoutMicros url label parser = do
  eReq <- try (parseRequest url) :: IO (Either HttpException Request)
  case eReq of
    Left _ -> pure (Left (label <> ": invalid URL"))
    Right baseReq -> do
      let req =
            baseReq
              { requestHeaders =
                  [ (hUserAgent, fxUserAgent),
                    (hAccept, "application/json")
                  ],
                responseTimeout = responseTimeoutMicro timeoutMicros
              }
      eRes <- try (httpLbs req manager) :: IO (Either HttpException (Response BL.ByteString))
      case eRes of
        Left _ -> pure (Left (label <> ": network error"))
        Right resp ->
          let code = statusCode (responseStatus resp)
           in if code == 200
                then pure (parser (responseBody resp))
                else pure (Left (label <> ": HTTP " <> T.pack (show code)))

-- ------------------------------------------------------------ JSON parsing

extractNumericRates :: Map Text Value -> Map Text Double
extractNumericRates raw =
  sanitizePerUsdRates . Map.fromList $
    mapMaybe
      ( \(k, v) -> case v of
          Number sci -> Just (k, toRealFloat sci)
          _ -> Nothing
      )
      (Map.toList raw)

unixToDay :: Integer -> Day
unixToDay = utctDay . posixSecondsToUTCTime . fromIntegral

-- | ExchangeRate-API v6 open/paid format:
-- @{"result":"success","time_last_update_unix":...,"base_code":"USD","rates":{...}}@
-- (also accepts @conversion_rates@ used by paid v6 endpoints and @timestamp@ used by OpenExchangeRates).
data ExchangeRatePayload = ExchangeRatePayload
  { erResult :: Maybe Text,
    erErrorType :: Maybe Text,
    erBaseCode :: Maybe Text,
    erBase :: Maybe Text,
    erUpdateUnix :: Maybe Integer,
    erTimestamp :: Maybe Integer,
    erDate :: Maybe Day,
    erRates :: Maybe (Map Text Value),
    erConversionRates :: Maybe (Map Text Value)
  }

instance FromJSON ExchangeRatePayload where
  parseJSON = withObject "ExchangeRatePayload" $ \o ->
    ExchangeRatePayload
      <$> o .:? "result"
      <*> o .:? "error-type"
      <*> o .:? "base_code"
      <*> o .:? "base"
      <*> o .:? "time_last_update_unix"
      <*> o .:? "timestamp"
      <*> o .:? "date"
      <*> o .:? "rates"
      <*> o .:? "conversion_rates"

parseExchangeRateApi :: Day -> BL.ByteString -> Either Text FxSnapshot
parseExchangeRateApi today = parseExchangeRateApiWithSource today "ExchangeRate-API"

parseExchangeRateApiWithSource :: Day -> Text -> BL.ByteString -> Either Text FxSnapshot
parseExchangeRateApiWithSource today sourceLabel raw =
  case eitherDecode raw :: Either String ExchangeRatePayload of
    Left err -> Left (sourceLabel <> ": invalid JSON (" <> T.pack err <> ")")
    Right p ->
      case p.erResult of
        Just r | T.toLower r /= "success" ->
          Left (sourceLabel <> ": API error (" <> fromMaybe r p.erErrorType <> ")")
        _ ->
          case checkUsdBase sourceLabel (firstPresent p.erBaseCode p.erBase) of
            Left err -> Left err
            Right () ->
              case firstPresent p.erRates p.erConversionRates of
                Nothing -> Left (sourceLabel <> ": missing rates object")
                Just rawRates ->
                  let ratesMap = extractNumericRates rawRates
                      asOfDay =
                        fromMaybe today $
                          firstPresent
                            (fmap unixToDay (firstPresent p.erUpdateUnix p.erTimestamp))
                            p.erDate
                   in if Map.size ratesMap < 2
                        then Left (sourceLabel <> ": returned no usable exchange rates")
                        else
                          Right
                            FxSnapshot
                              { asOf = asOfDay,
                                source = sourceLabel,
                                perUsdRates = ratesMap
                              }

-- | Fawaz Ahmed Currency API format:
-- @{"date":"2026-12-18","usd":{"eur":0.92,"ars":1617.6,...}}@
data CurrencyApiPayload = CurrencyApiPayload
  { caDate :: Maybe Day,
    caUsd :: Map Text Value
  }

instance FromJSON CurrencyApiPayload where
  parseJSON = withObject "CurrencyApiPayload" $ \o ->
    CurrencyApiPayload
      <$> o .:? "date"
      <*> o .: "usd"

parseCurrencyApi :: Day -> Text -> BL.ByteString -> Either Text FxSnapshot
parseCurrencyApi today sourceLabel raw =
  case eitherDecode raw :: Either String CurrencyApiPayload of
    Left err -> Left (sourceLabel <> ": invalid JSON (" <> T.pack err <> ")")
    Right p ->
      let ratesMap = extractNumericRates p.caUsd
          asOfDay = fromMaybe today p.caDate
       in if Map.size ratesMap < 2
            then Left (sourceLabel <> ": returned no usable exchange rates")
            else
              Right
                FxSnapshot
                  { asOf = asOfDay,
                    source = sourceLabel,
                    perUsdRates = ratesMap
                  }

-- | Frankfurter / ECB format:
-- @{"amount":1.0,"base":"USD","date":"2026-12-18","rates":{"EUR":0.92,...}}@
data FrankfurterPayload = FrankfurterPayload
  { ffBase :: Maybe Text,
    ffDate :: Maybe Day,
    ffRates :: Map Text Value
  }

instance FromJSON FrankfurterPayload where
  parseJSON = withObject "FrankfurterPayload" $ \o ->
    FrankfurterPayload
      <$> o .:? "base"
      <*> o .:? "date"
      <*> o .: "rates"

parseFrankfurterApi :: Day -> BL.ByteString -> Either Text FxSnapshot
parseFrankfurterApi today = parseFrankfurterApiWithSource today "ECB (Frankfurter)"

parseFrankfurterApiWithSource :: Day -> Text -> BL.ByteString -> Either Text FxSnapshot
parseFrankfurterApiWithSource today sourceLabel raw =
  case eitherDecode raw :: Either String FrankfurterPayload of
    Left err -> Left (sourceLabel <> ": invalid JSON (" <> T.pack err <> ")")
    Right p ->
      case checkUsdBase sourceLabel p.ffBase of
        Left err -> Left err
        Right () ->
          let ratesMap = extractNumericRates p.ffRates
              asOfDay = fromMaybe today p.ffDate
           in if Map.size ratesMap < 2
                then Left (sourceLabel <> ": returned no usable exchange rates")
                else
                  Right
                    FxSnapshot
                      { asOf = asOfDay,
                        source = sourceLabel,
                        perUsdRates = ratesMap
                      }

-- | Flexible parser for custom FX URLs: accepts ExchangeRate-API, OpenExchangeRates,
-- Frankfurter/ECB, and Currency-API payloads.
parseAnyFxPayload :: Day -> Text -> BL.ByteString -> Either Text FxSnapshot
parseAnyFxPayload today sourceLabel raw =
  case parseExchangeRateApiWithSource today sourceLabel raw of
    Right snap -> Right snap
    Left err1 ->
      case parseCurrencyApi today sourceLabel raw of
        Right snap -> Right snap
        Left err2 ->
          case parseFrankfurterApiWithSource today sourceLabel raw of
            Right snap -> Right snap
            Left _ -> Left (err1 <> " / " <> err2)

checkUsdBase :: Text -> Maybe Text -> Either Text ()
checkUsdBase sourceLabel = \case
  Nothing -> Right ()
  Just b
    | T.toUpper (T.strip b) == "USD" -> Right ()
    | otherwise -> Left (sourceLabel <> ": expected USD base, got " <> b)

firstPresent :: Maybe a -> Maybe a -> Maybe a
firstPresent (Just x) _ = Just x
firstPresent Nothing y = y
