-- | Sign-in, registration, verification, password-reset, and account-deletion payloads.
module AuthDTO
  ( RegistrationMode (..),
    parseRegistrationMode,
    AuthConfigDTO (..),
    LoginRequest (..),
    RegisterRequest (..),
    RegisterResponse (..),
    VerifyEmailRequest (..),
    ForgotPasswordRequest (..),
    ResetPasswordRequest (..),
    ChangePasswordRequest (..),
    DeleteConfirmationRequest (..),
    DeleteConfirmationResponse (..),
    UserDTO (..),
    UserResponse (..),
    LogoutResponse (..),
  )
where

import Control.Lens ((&), (?~))
import Data.Aeson
import Data.OpenApi (NamedSchema (..), OpenApiType (OpenApiString), ToSchema (..), enum_, genericDeclareNamedSchema, type_)
import Data.Text (Text)
import qualified Data.Text as T
import Data.Time (UTCTime)
import GHC.Generics (Generic)

import JsonOptions (jsonOptions, schemaOptions)

-- | Self-service sign-up mode configured on the server.
data RegistrationMode
  = RegInvite
  | RegOpen
  | RegClosed
  deriving stock (Eq, Show, Generic)

parseRegistrationMode :: Text -> RegistrationMode
parseRegistrationMode raw =
  case T.toLower (T.strip raw) of
    "open" -> RegOpen
    "closed" -> RegClosed
    _ -> RegInvite

instance ToJSON RegistrationMode where
  toJSON = \case
    RegInvite -> String "invite"
    RegOpen -> String "open"
    RegClosed -> String "closed"

instance FromJSON RegistrationMode where
  parseJSON = withText "RegistrationMode" $ \case
    "invite" -> pure RegInvite
    "open" -> pure RegOpen
    "closed" -> pure RegClosed
    other -> fail ("Unknown registrationMode: " <> T.unpack other)

instance ToSchema RegistrationMode where
  declareNamedSchema _ =
    pure $
      NamedSchema
        (Just "RegistrationMode")
        (mempty & type_ ?~ OpenApiString & enum_ ?~ [String "invite", String "open", String "closed"])

-- | Public auth capability config read by clients before showing sign-up controls.
data AuthConfigDTO = AuthConfigDTO
  { registrationMode :: RegistrationMode,
    emailVerificationRequired :: Bool
  }
  deriving stock (Eq, Show, Generic)

instance ToJSON AuthConfigDTO where toJSON = genericToJSON jsonOptions

instance ToSchema AuthConfigDTO where declareNamedSchema = genericDeclareNamedSchema schemaOptions

-- | @{ username, password, rememberMe? }@; @email@ is accepted in place of @username@.
data LoginRequest = LoginRequest
  { username :: Maybe Text,
    email :: Maybe Text,
    password :: Text,
    rememberMe :: Maybe Bool
  }
  deriving stock (Eq, Show, Generic)

instance FromJSON LoginRequest where
  parseJSON = withObject "LoginRequest" $ \o ->
    LoginRequest <$> o .:? "username" <*> o .:? "email" <*> o .: "password" <*> o .:? "rememberMe"

instance ToSchema LoginRequest where declareNamedSchema = genericDeclareNamedSchema schemaOptions

-- | @{ email, password, inviteCode?, rememberMe? }@
data RegisterRequest = RegisterRequest
  { email :: Text,
    password :: Text,
    inviteCode :: Maybe Text,
    rememberMe :: Maybe Bool
  }
  deriving stock (Eq, Show, Generic)

instance FromJSON RegisterRequest where parseJSON = genericParseJSON jsonOptions

instance ToSchema RegisterRequest where declareNamedSchema = genericDeclareNamedSchema schemaOptions

-- | @key@ is serialized as @"id"@ (see JsonOptions).
data UserDTO = UserDTO
  { key :: Text,
    username :: Text,
    emailVerified :: Bool
  }
  deriving stock (Eq, Show, Generic)

instance ToJSON UserDTO where
  toJSON u =
    object
      [ "id" .= u.key,
        "username" .= u.username,
        "emailVerified" .= u.emailVerified
      ]

instance ToSchema UserDTO where declareNamedSchema = genericDeclareNamedSchema schemaOptions

-- | Returned by @POST /api/auth/register@.
data RegisterResponse = RegisterResponse
  { user :: UserDTO,
    emailVerificationRequired :: Bool,
    signedIn :: Bool
  }
  deriving stock (Eq, Show, Generic)

instance ToJSON RegisterResponse where toJSON = genericToJSON jsonOptions

instance ToSchema RegisterResponse where declareNamedSchema = genericDeclareNamedSchema schemaOptions

newtype VerifyEmailRequest = VerifyEmailRequest {token :: Text}
  deriving stock (Eq, Show, Generic)

instance FromJSON VerifyEmailRequest where parseJSON = genericParseJSON jsonOptions

instance ToSchema VerifyEmailRequest where declareNamedSchema = genericDeclareNamedSchema schemaOptions

newtype ForgotPasswordRequest = ForgotPasswordRequest {email :: Text}
  deriving stock (Eq, Show, Generic)

instance FromJSON ForgotPasswordRequest where parseJSON = genericParseJSON jsonOptions

instance ToSchema ForgotPasswordRequest where declareNamedSchema = genericDeclareNamedSchema schemaOptions

data ResetPasswordRequest = ResetPasswordRequest
  { token :: Text,
    newPassword :: Text
  }
  deriving stock (Eq, Show, Generic)

instance FromJSON ResetPasswordRequest where parseJSON = genericParseJSON jsonOptions

instance ToSchema ResetPasswordRequest where declareNamedSchema = genericDeclareNamedSchema schemaOptions

data ChangePasswordRequest = ChangePasswordRequest
  { currentPassword :: Text,
    newPassword :: Text
  }
  deriving stock (Eq, Show, Generic)

instance FromJSON ChangePasswordRequest where parseJSON = genericParseJSON jsonOptions

instance ToSchema ChangePasswordRequest where declareNamedSchema = genericDeclareNamedSchema schemaOptions

newtype DeleteConfirmationRequest = DeleteConfirmationRequest {password :: Text}
  deriving stock (Eq, Show, Generic)

instance FromJSON DeleteConfirmationRequest where parseJSON = genericParseJSON jsonOptions

instance ToSchema DeleteConfirmationRequest where declareNamedSchema = genericDeclareNamedSchema schemaOptions

data DeleteConfirmationResponse = DeleteConfirmationResponse
  { confirmationToken :: Text,
    expiresAt :: UTCTime
  }
  deriving stock (Eq, Show, Generic)

instance ToJSON DeleteConfirmationResponse where toJSON = genericToJSON jsonOptions

instance ToSchema DeleteConfirmationResponse where declareNamedSchema = genericDeclareNamedSchema schemaOptions

-- | @{ user }@
newtype UserResponse = UserResponse {user :: UserDTO}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToJSON)

instance ToSchema UserResponse

-- | @{ ok: true }@
newtype LogoutResponse = LogoutResponse {ok :: Bool}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToJSON)

instance ToSchema LogoutResponse
