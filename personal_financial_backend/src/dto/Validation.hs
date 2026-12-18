-- | Business-rule validation for request bodies. Shape errors (missing field,
-- wrong JSON type) are 400 INVALID_REQUEST_BODY from Servant's body parser;
-- the rules here are 422 VALIDATION_FAILED with one message per field:
--
-- > { "errorCode": "VALIDATION_FAILED", "errorMessage": "...",
-- >   "errorDetails": { "fields": { "name": "Must be 1 to 80 characters" } } }
module Validation
  ( Check,
    check,
    runChecks,
    requireText,
    optionalText,
    emailAddress,
    passwordField,
    currencyCode,
    currencyCodeField,
    oneOf,
    notFuture,
    today,
    normalizeOptional,
  )
where

import Control.Monad.IO.Class (liftIO)
import Data.Aeson (object, (.=))
import qualified Data.Aeson.Key as Key
import Data.Char (isAsciiUpper)
import Data.Maybe (catMaybes)
import Data.Text (Text)
import qualified Data.Text as T
import Data.Time (Day, addDays, getZonedTime, localDay, zonedTimeToLocalTime)
import Servant (Handler, err422, throwError)

import ApiError (apiErrorWithDetails)

-- | A failed rule: (field, message).
type Check = Maybe (Text, Text)

check :: Bool -> Text -> Text -> Check
check ok field message = if ok then Nothing else Just (field, message)

runChecks :: [Check] -> Handler ()
runChecks checks = case catMaybes checks of
  [] -> pure ()
  failures ->
    throwError $
      apiErrorWithDetails
        err422
        "VALIDATION_FAILED"
        "Some fields are invalid."
        (Just (object ["fields" .= object [Key.fromText f .= m | (f, m) <- failures]]))

-- | Trimmed text of 1..max characters.
requireText :: Text -> Int -> Text -> Check
requireText field maxLen value =
  let len = T.length (T.strip value)
   in check (len >= 1 && len <= maxLen) field ("Must be 1 to " <> tshow maxLen <> " characters")

-- | Optional text of at most max characters.
optionalText :: Text -> Int -> Maybe Text -> Check
optionalText field maxLen value =
  check (maybe True ((<= maxLen) . T.length . T.strip) value) field ("Must be at most " <> tshow maxLen <> " characters")

-- | Basic pragmatic email address check (trimmed, <= 120 chars, @ with non-empty local and dotted domain, no whitespace).
emailAddress :: Text -> Text -> Check
emailAddress field raw =
  let s = T.strip raw
      len = T.length s
      valid = case T.splitOn "@" s of
        [localPart, domainPart] ->
          not (T.null localPart)
            && not (T.null domainPart)
            && T.isInfixOf "." domainPart
            && not (T.isPrefixOf "." domainPart)
            && not (T.isSuffixOf "." domainPart)
            && not (T.any (\c -> c <= ' ') s)
        _ -> False
   in check (len >= 5 && len <= 120 && valid) field "Enter a valid email address"

-- | Password strength check matching CLI @user add@ (8 to 128 characters).
passwordField :: Text -> Text -> Check
passwordField field value =
  let len = T.length value
   in check (len >= 8 && len <= 128) field "Must be between 8 and 128 characters"

-- | ISO 4217-style code: three uppercase ASCII letters.
currencyCode :: Text -> Check
currencyCode = currencyCodeField "currency"

currencyCodeField :: Text -> Text -> Check
currencyCodeField field value =
  check (T.length value == 3 && T.all isAsciiUpper value) field "Must be a 3-letter uppercase currency code (e.g. USD)"

oneOf :: Text -> [Text] -> Text -> Check
oneOf field allowed value =
  check (value `elem` allowed) field ("Must be one of: " <> T.intercalate ", " allowed)

-- | Not after today. One day of slack absorbs clients in time zones ahead of the server.
notFuture :: Day -> Text -> Day -> Check
notFuture now field day = check (day <= addDays 1 now) field "Can't be in the future"

-- | The server's local calendar date.
today :: Handler Day
today = liftIO (localDay . zonedTimeToLocalTime <$> getZonedTime)

tshow :: (Show a) => a -> Text
tshow = T.pack . show

-- | Empty/whitespace-only optional text becomes Nothing; other text is trimmed.
normalizeOptional :: Maybe Text -> Maybe Text
normalizeOptional value = case T.strip <$> value of
  Just t | not (T.null t) -> Just t
  _ -> Nothing
