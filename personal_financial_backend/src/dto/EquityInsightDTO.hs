-- | CamelCase JSON DTOs and OpenAPI schemas for equity technical analysis.
module EquityInsightDTO
  ( EquityIndicatorsDTO (..),
    EquityInsightDTO (..),
    toIndicatorsDTO,
    toInsightDTO,
  )
where

import Control.Lens ((&), (?~))
import Data.Aeson (FromJSON (..), ToJSON (..), Value (..), genericParseJSON, genericToJSON, withText)
import Data.OpenApi
  ( NamedSchema (..),
    OpenApiType (..),
    ToParamSchema (..),
    ToSchema (..),
    enum_,
    genericDeclareNamedSchema,
    type_,
  )
import Data.Proxy (Proxy (..))
import Data.Text (Text)
import GHC.Generics (Generic)

import EquityIndicators (IndicatorSnapshot (..))
import EquitySignals (EquitySignal (..), SignalEvaluation (..), signalFromText, signalToText)
import JsonOptions (jsonOptions, schemaOptions)

instance ToJSON EquitySignal where
  toJSON = String . signalToText

instance FromJSON EquitySignal where
  parseJSON = withText "EquitySignal" $ maybe (fail "signal must be BUY, HOLD, or SELL") pure . signalFromText

instance ToSchema EquitySignal where
  declareNamedSchema _ = pure $ NamedSchema (Just "EquitySignal") (toParamSchema (Proxy :: Proxy EquitySignal))

instance ToParamSchema EquitySignal where
  toParamSchema _ = mempty & type_ ?~ OpenApiString & enum_ ?~ ["BUY", "HOLD", "SELL"]

-- | Computed technical indicator snapshot (camelCase).
data EquityIndicatorsDTO = EquityIndicatorsDTO
  { close :: Double,
    volume :: Double,
    rsi :: Maybe Double,
    macdHistogram :: Maybe Double,
    macdLine :: Maybe Double,
    macdSignal :: Maybe Double,
    bbUpper :: Maybe Double,
    bbLower :: Maybe Double,
    bbPctB :: Maybe Double,
    sma50 :: Maybe Double,
    sma200 :: Maybe Double,
    volumeAvg20d :: Maybe Double,
    volumeSpike :: Bool
  }
  deriving stock (Eq, Show, Generic)

instance ToJSON EquityIndicatorsDTO where
  toJSON = genericToJSON jsonOptions

instance FromJSON EquityIndicatorsDTO where
  parseJSON = genericParseJSON jsonOptions

instance ToSchema EquityIndicatorsDTO where
  declareNamedSchema = genericDeclareNamedSchema schemaOptions

-- | Full equity analysis response for a single ticker (camelCase).
data EquityInsightDTO = EquityInsightDTO
  { ticker :: Text,
    signal :: EquitySignal,
    score :: Int,
    emoji :: Text,
    reasons :: [Text],
    aiSummary :: Maybe Text,
    aiNote :: Maybe Text,
    indicators :: EquityIndicatorsDTO
  }
  deriving stock (Eq, Show, Generic)

instance ToJSON EquityInsightDTO where
  toJSON = genericToJSON jsonOptions

instance FromJSON EquityInsightDTO where
  parseJSON = genericParseJSON jsonOptions

instance ToSchema EquityInsightDTO where
  declareNamedSchema = genericDeclareNamedSchema schemaOptions

toIndicatorsDTO :: IndicatorSnapshot -> EquityIndicatorsDTO
toIndicatorsDTO ind =
  EquityIndicatorsDTO
    { close = ind.close,
      volume = ind.volume,
      rsi = ind.rsi,
      macdHistogram = ind.macdHistogram,
      macdLine = ind.macdLine,
      macdSignal = ind.macdSignal,
      bbUpper = ind.bbUpper,
      bbLower = ind.bbLower,
      bbPctB = ind.bbPctB,
      sma50 = ind.sma50,
      sma200 = ind.sma200,
      volumeAvg20d = ind.volumeAvg20d,
      volumeSpike = ind.volumeSpike
    }

toInsightDTO :: SignalEvaluation -> Maybe Text -> Maybe Text -> EquityInsightDTO
toInsightDTO ev summary note =
  EquityInsightDTO
    { ticker = ev.ticker,
      signal = ev.signal,
      score = ev.score,
      emoji = ev.emoji,
      reasons = ev.reasons,
      aiSummary = summary,
      aiNote = note,
      indicators = toIndicatorsDTO ev.indicators
    }
