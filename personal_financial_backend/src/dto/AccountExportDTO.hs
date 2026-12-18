-- | Portable JSON archive returned by @GET /api/account/export@ (GDPR Art. 20).
-- Includes every user-owned domain record and explicitly omits authentication
-- secrets (password hashes, session token hashes, and single-use auth tokens).
module AccountExportDTO
  ( ExportAccountDTO (..),
    ExportShoppingDTO (..),
    ExportNudgesDTO (..),
    AccountExportDTO (..),
    exportSchemaVersion,
  )
where

import Data.Aeson (ToJSON (..), genericToJSON)
import Data.OpenApi (ToSchema (..), genericDeclareNamedSchema)
import Data.Text (Text)
import Data.Time (UTCTime)
import GHC.Generics (Generic)

import ExpenseDTO (ExpenseDTO)
import HoldingDTO (AssetDTO, ValuationDTO)
import InvestorProfileDTO (InvestorProfileDTO)
import JsonOptions (jsonOptions, schemaOptions)
import NudgeDTO (NudgeGoalDTO, NudgeLogDTO)
import PreferencesDTO (Preferences)
import ProfileDTO (ProfileDTO)
import ShoppingDTO (ProductDTO, ShoppingListDetailDTO, StoreDTO)

-- | Version of the account export JSON schema.
exportSchemaVersion :: Int
exportSchemaVersion = 1

-- | Non-secret account metadata for the signed-in user.
data ExportAccountDTO = ExportAccountDTO
  { key :: Text,
    username :: Text,
    status :: Text,
    emailVerified :: Bool,
    emailVerifiedAt :: Maybe UTCTime,
    createdAt :: UTCTime
  }
  deriving stock (Eq, Show, Generic)

instance ToJSON ExportAccountDTO where
  toJSON = genericToJSON jsonOptions

instance ToSchema ExportAccountDTO where
  declareNamedSchema = genericDeclareNamedSchema schemaOptions

-- | All shopping data owned by the user (stores, product catalog, and detailed lists).
data ExportShoppingDTO = ExportShoppingDTO
  { stores :: [StoreDTO],
    products :: [ProductDTO],
    lists :: [ShoppingListDetailDTO]
  }
  deriving stock (Eq, Show, Generic)

instance ToJSON ExportShoppingDTO where
  toJSON = genericToJSON jsonOptions

instance ToSchema ExportShoppingDTO where
  declareNamedSchema = genericDeclareNamedSchema schemaOptions

-- | Behavioral nudges configuration and complete resolution history.
data ExportNudgesDTO = ExportNudgesDTO
  { goal :: Maybe NudgeGoalDTO,
    logs :: [NudgeLogDTO]
  }
  deriving stock (Eq, Show, Generic)

instance ToJSON ExportNudgesDTO where
  toJSON = genericToJSON jsonOptions

instance ToSchema ExportNudgesDTO where
  declareNamedSchema = genericDeclareNamedSchema schemaOptions

-- | Complete self-service GDPR data export payload.
data AccountExportDTO = AccountExportDTO
  { schemaVersion :: Int,
    exportedAt :: UTCTime,
    account :: ExportAccountDTO,
    profile :: Maybe ProfileDTO,
    preferences :: Preferences,
    investorProfile :: Maybe InvestorProfileDTO,
    assets :: [AssetDTO],
    valuations :: [ValuationDTO],
    expenses :: [ExpenseDTO],
    shopping :: ExportShoppingDTO,
    nudges :: ExportNudgesDTO
  }
  deriving stock (Eq, Show, Generic)

instance ToJSON AccountExportDTO where
  toJSON = genericToJSON jsonOptions

instance ToSchema AccountExportDTO where
  declareNamedSchema = genericDeclareNamedSchema schemaOptions
