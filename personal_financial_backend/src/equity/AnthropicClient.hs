-- | Minimal HTTP client for Anthropic's Messages API to generate concise
-- plain-language narratives for technical equity signals.
-- Port of @equity-insights/src/equity_insights/ai_summary.py@.
module AnthropicClient
  ( generateAiSummary,
    buildPrompt,
    parseAnthropicResponse,
  )
where

import Control.Exception (try)
import Data.Aeson (FromJSON (..), eitherDecode, encode, object, withObject, (.:), (.:?), (.=))
import qualified Data.ByteString.Lazy as BL
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Network.HTTP.Client
  ( HttpException,
    Manager,
    Request (..),
    RequestBody (..),
    Response,
    httpLbs,
    parseRequest,
    responseBody,
    responseStatus,
    responseTimeoutMicro,
  )
import Network.HTTP.Types (hContentType, statusCode)
import Numeric (showFFloat)

import EquityIndicators (IndicatorSnapshot (..))
import EquitySignals (SignalEvaluation (..), signalToText)

anthropicUrl :: String
anthropicUrl = "https://api.anthropic.com/v1/messages"

-- | Build the single-paragraph analyst prompt from a computed signal evaluation.
buildPrompt :: SignalEvaluation -> Text
buildPrompt ev =
  let ind = ev.indicators
      scoreTxt = (if ev.score >= 0 then "+" else "") <> T.pack (show ev.score)
      reasonsTxt = T.intercalate "\n" (map ("  - " <>) ev.reasons)
   in T.unlines
        [ "You are an equity research analyst writing concise, plain-language summaries",
          "for retail investors. Given the technical analysis below for " <> ev.ticker <> ", write",
          "ONE paragraph (3-5 sentences) explaining:",
          "- What the data suggests (bullish / bearish / neutral)",
          "- Which specific indicators are driving the signal",
          "- Any notable risks or caveats",
          "- Whether the signal is worth acting on right now",
          "",
          "Be factual, avoid jargon, and do not give direct financial advice.",
          "",
          "Technical snapshot for " <> ev.ticker <> ":",
          "  Signal : " <> signalToText ev.signal <> " (score " <> scoreTxt <> ")",
          "  Price  : " <> fmt2 ind.close,
          "  RSI    : " <> maybe "N/A" fmt1 ind.rsi,
          "  MACD histogram : " <> maybe "N/A" fmt4 ind.macdHistogram,
          "  Bollinger %B   : " <> maybe "N/A" fmt2 ind.bbPctB,
          "  SMA-50 / SMA-200 : " <> maybe "N/A" fmt2 ind.sma50 <> " / " <> maybe "N/A" fmt2 ind.sma200,
          "  Volume spike   : " <> if ind.volumeSpike then "Yes" else "No",
          "",
          "Key reasons:",
          reasonsTxt
        ]

-- | Call Anthropic Messages API for a single ticker.
-- Returns @Right (Just text)@ on success, @Right Nothing@ on refusal/empty text,
-- or @Left reason@ on HTTP/auth/parse errors.
generateAiSummary :: Manager -> Text -> Text -> SignalEvaluation -> IO (Either Text (Maybe Text))
generateAiSummary manager apiKey model ev = do
  eReq <- try (parseRequest anthropicUrl) :: IO (Either HttpException Request)
  case eReq of
    Left _ -> pure (Left "Invalid Anthropic API URL.")
    Right baseReq -> do
      let payload =
            object
              [ "model" .= model,
                "max_tokens" .= (512 :: Int),
                "messages"
                  .= [ object
                         [ "role" .= ("user" :: Text),
                           "content" .= buildPrompt ev
                         ]
                     ]
              ]
          req =
            baseReq
              { method = "POST",
                requestHeaders =
                  [ ("x-api-key", TE.encodeUtf8 apiKey),
                    ("anthropic-version", "2023-06-01"),
                    (hContentType, "application/json")
                  ],
                requestBody = RequestBodyLBS (encode payload),
                responseTimeout = responseTimeoutMicro (20 * 1000000)
              }
      eRes <- try (httpLbs req manager) :: IO (Either HttpException (Response BL.ByteString))
      case eRes of
        Left _ -> pure (Left "AI summary could not be generated due to an upstream network error.")
        Right resp ->
          let code = statusCode (responseStatus resp)
           in case code of
                200 -> pure (parseAnthropicResponse (responseBody resp))
                401 -> pure (Left "AI summary skipped: Anthropic authentication failed.")
                403 -> pure (Left "AI summary skipped: Anthropic authentication failed.")
                _ -> pure (Left ("AI summary could not be generated (Anthropic HTTP " <> T.pack (show code) <> ")."))

-- ------------------------------------------------------------ JSON parsing

data AnthropicResponse = AnthropicResponse
  { stopReason :: Maybe Text,
    content :: [AnthropicBlock]
  }

instance FromJSON AnthropicResponse where
  parseJSON = withObject "AnthropicResponse" $ \o ->
    AnthropicResponse <$> o .:? "stop_reason" <*> o .: "content"

data AnthropicBlock = AnthropicBlock
  { blockType :: Text,
    blockText :: Maybe Text
  }

instance FromJSON AnthropicBlock where
  parseJSON = withObject "AnthropicBlock" $ \o ->
    AnthropicBlock <$> o .: "type" <*> o .:? "text"

parseAnthropicResponse :: BL.ByteString -> Either Text (Maybe Text)
parseAnthropicResponse raw =
  case eitherDecode raw :: Either String AnthropicResponse of
    Left err -> Left ("Could not parse Anthropic response: " <> T.pack err)
    Right resp
      | resp.stopReason == Just "refusal" -> Right Nothing
      | otherwise ->
          let combined = T.strip . T.concat . mapMaybe extractText $ resp.content
           in Right (if T.null combined then Nothing else Just combined)
  where
    extractText :: AnthropicBlock -> Maybe Text
    extractText b
      | b.blockType == "text" = b.blockText
      | otherwise = Nothing

fmt1, fmt2, fmt4 :: Double -> Text
fmt1 x = T.pack (showFFloat (Just 1) x "")
fmt2 x = T.pack (showFFloat (Just 2) x "")
fmt4 x = T.pack (showFFloat (Just 4) x "")
