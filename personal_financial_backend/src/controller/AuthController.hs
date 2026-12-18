-- | Sign-in, self-service registration, email verification, password reset/change,
-- "sign out everywhere", and cascade account deletion handlers.
module AuthController
  ( CookieHeaders,
    AuthConfig (..),
    defaultAuthConfig,
    authConfigHandler,
    loginHandler,
    registerHandler,
    verifyEmailHandler,
    resendVerificationHandler,
    forgotPasswordHandler,
    resetPasswordHandler,
    changePasswordHandler,
    logoutHandler,
    logoutAllHandler,
    meHandler,
    requestDeleteConfirmationHandler,
    deleteAccountHandler,
    -- * Pure validation helpers (exported for unit tests)
    registerChecks,
    resetPasswordChecks,
    changePasswordChecks,
  )
where

import Control.Monad (when)
import Control.Monad.IO.Class (liftIO)
import Data.Aeson (object, (.=))
import Data.Maybe (fromMaybe, isJust, isNothing)
import Data.Text (Text)
import qualified Data.Text as T
import Data.Text.Encoding (encodeUtf8)
import Data.Time (NominalDiffTime, addUTCTime, getCurrentTime)
import qualified Data.UUID as UUID
import Data.UUID.V4 (nextRandom)
import Hasql.Pool (Pool)
import Servant
import Web.Cookie (SetCookie)

import AccountRepo
import ApiError (throwApiError, throwRateLimited)
import AuthDTO
import DbRun (runDb)
import EmailService
  ( EmailEnv,
    sendPasswordChangedEmail,
    sendPasswordResetEmail,
    sendVerificationEmail,
  )
import Password (burnVerification, hashPassword, verifyPassword)
import ProfileRepo (findProfile)
import RateLimiter
  ( RateLimitConfig (..),
    RateLimitDecision (..),
    RateLimitEnv (..),
    RateLimitRule (..),
    isLimitExceededAt,
    recordHitAt,
    resetKey,
  )
import Session
import SessionRepo
import Tables (AuthToken (..), Profile (..), Session (..), User (..))
import UserRepo (findEnabledUserForEmail, findUserById, findUserByUsername)
import Validation (Check, check, emailAddress, passwordField, requireText, runChecks)

type CookieHeaders a = Headers '[Header "Set-Cookie" SetCookie] a

data AuthConfig = AuthConfig
  { registrationMode :: RegistrationMode,
    requireEmailVerification :: Bool,
    verifyTokenTtl :: NominalDiffTime,
    resetTokenTtl :: NominalDiffTime,
    deleteTokenTtl :: NominalDiffTime
  }
  deriving stock (Eq, Show)

defaultAuthConfig :: AuthConfig
defaultAuthConfig =
  AuthConfig
    { registrationMode = RegInvite,
      requireEmailVerification = False,
      verifyTokenTtl = 24 * 60 * 60,
      resetTokenTtl = 60 * 60,
      deleteTokenTtl = 5 * 60
    }

invalidCredentials :: Handler a
invalidCredentials = throwApiError err401 "INVALID_CREDENTIALS" "Username or password is incorrect."

-- -------------------------------------------------------------- Validation

registerChecks :: RegistrationMode -> RegisterRequest -> [Check]
registerChecks mode req =
  [ emailAddress "email" req.email,
    passwordField "password" req.password,
    case mode of
      RegInvite ->
        let codePresent = maybe False (not . T.null . T.strip) req.inviteCode
         in check codePresent "inviteCode" "An invite code is required to register"
      _ -> Nothing
  ]

resetPasswordChecks :: ResetPasswordRequest -> [Check]
resetPasswordChecks req =
  [ requireText "token" 256 req.token,
    passwordField "newPassword" req.newPassword
  ]

changePasswordChecks :: ChangePasswordRequest -> [Check]
changePasswordChecks req =
  [ requireText "currentPassword" 128 req.currentPassword,
    passwordField "newPassword" req.newPassword
  ]

-- ---------------------------------------------------------------- Handlers

authConfigHandler :: AuthConfig -> Handler AuthConfigDTO
authConfigHandler cfg =
  pure
    AuthConfigDTO
      { registrationMode = cfg.registrationMode,
        emailVerificationRequired = cfg.requireEmailVerification
      }

loginHandler :: Pool -> SessionConfig -> AuthConfig -> RateLimitEnv -> LoginRequest -> Handler (CookieHeaders UserResponse)
loginHandler pool cfg authCfg rlEnv body = do
  let name = T.strip (fromMaybe "" (nonBlank body.username <> nonBlank body.email))
      rlCfg = rlEnv.rateLimitConfig
      acctKey = "login-acct:" <> T.toLower name
      acctWin = fromIntegral (max 1 rlCfg.authWindowSeconds)
      acctRule = RateLimitRule rlCfg.loginAccountMax acctWin
      acctLimitActive = rlCfg.rateLimitEnabled && rlCfg.loginAccountMax > 0
  user <-
    if T.null name || T.null body.password
      then invalidCredentials
      else do
        when acctLimitActive $ do
          nowCheck <- liftIO rlEnv.nowFn
          liftIO (isLimitExceededAt nowCheck rlEnv.accountLimiter acctKey acctRule) >>= \case
            RateLimitAllowed _ -> pure ()
            RateLimitExceeded retrySecs ->
              throwRateLimited
                "RATE_LIMITED"
                "Too many failed sign-in attempts. Please try again later."
                retrySecs
                (Just (object ["retryAfterSeconds" .= retrySecs]))
        let recordFail =
              when acctLimitActive $ do
                nowFail <- liftIO rlEnv.nowFn
                liftIO (recordHitAt nowFail rlEnv.accountLimiter acctKey acctWin)
        runDb "USER" (findUserByUsername name pool) >>= \case
          (u : _)
            | verifyPassword body.password u.passwordHash -> do
                when acctLimitActive $ liftIO (resetKey rlEnv.accountLimiter acctKey)
                pure u
            | otherwise -> recordFail >> invalidCredentials
          [] ->
            burnVerification body.password `seq` (recordFail >> invalidCredentials)
  if user.status /= "enabled"
    then throwApiError err403 "ACCOUNT_DISABLED" "This account is disabled."
    else
      if authCfg.requireEmailVerification && isNothing user.emailVerifiedAt
        then throwApiError err403 "EMAIL_NOT_VERIFIED" "Please verify your email address before signing in."
        else do
          now <- liftIO getCurrentTime
          let remember = fromMaybe False body.rememberMe
              lifetime = if remember then cfg.rememberTtl else cfg.ttl
          (token, h) <- liftIO newSessionToken
          runDb "SESSION" (deleteExpiredSessions now pool)
          runDb "SESSION" $
            insertSession Session {tokenHash = h, userId = user.userId, createdAt = now, expiresAt = addUTCTime lifetime now} pool
          pure $
            addHeader (sessionCookie cfg remember token) $
              UserResponse
                UserDTO
                  { key = user.userId,
                    username = user.username,
                    emailVerified = isJust user.emailVerifiedAt
                  }
  where
    nonBlank = \case
      Just t | not (T.null (T.strip t)) -> Just t
      _ -> Nothing

registerHandler ::
  Pool ->
  SessionConfig ->
  AuthConfig ->
  EmailEnv ->
  RegisterRequest ->
  Handler (CookieHeaders RegisterResponse)
registerHandler pool sessCfg authCfg emailEnv req = do
  when (authCfg.registrationMode == RegClosed) $
    throwApiError err403 "REGISTRATION_CLOSED" "Self-service registration is currently closed."
  runChecks (registerChecks authCfg.registrationMode req)
  let cleanEmail = T.toLower (T.strip req.email)
      mInvite = case authCfg.registrationMode of
        RegInvite -> req.inviteCode
        _ -> Nothing
  pwHash <- liftIO (hashPassword req.password)
  uid <- liftIO (UUID.toText <$> nextRandom)
  now <- liftIO getCurrentTime
  (verifyToken, verifyHash) <- liftIO newSessionToken
  let userRow =
        User
          { userId = uid,
            username = cleanEmail,
            passwordHash = pwHash,
            status = "enabled",
            emailVerifiedAt = Nothing,
            createdAt = now
          }
      verifyRow =
        AuthToken
          { tokenHash = verifyHash,
            userId = uid,
            purpose = "email_verification",
            expiresAt = addUTCTime authCfg.verifyTokenTtl now,
            usedAt = Nothing,
            createdAt = now
          }
      remember = fromMaybe False req.rememberMe
      lifetime = if remember then sessCfg.rememberTtl else sessCfg.ttl
  (mSessRow, mCookie) <-
    if authCfg.requireEmailVerification
      then pure (Nothing, Nothing)
      else do
        (sessTok, sessHash) <- liftIO newSessionToken
        let sessRow = Session {tokenHash = sessHash, userId = uid, createdAt = now, expiresAt = addUTCTime lifetime now}
        pure (Just sessRow, Just (sessionCookie sessCfg remember sessTok))
  res <- runDb "USER" (registerUserTx mInvite userRow verifyRow mSessRow now pool)
  case res of
    RegisterEmailTaken ->
      throwApiError err409 "EMAIL_ALREADY_REGISTERED" "An account with this email already exists."
    RegisterInvalidInvite ->
      runChecks [Just ("inviteCode", "Invalid, expired, or already used invite code")]
        >> throwApiError err422 "VALIDATION_FAILED" "Some fields are invalid."
    RegisterOk savedUser -> do
      _ <- liftIO (sendVerificationEmail emailEnv savedUser.username verifyToken)
      let resp =
            RegisterResponse
              { user =
                  UserDTO
                    { key = savedUser.userId,
                      username = savedUser.username,
                      emailVerified = isJust savedUser.emailVerifiedAt
                    },
                emailVerificationRequired = authCfg.requireEmailVerification,
                signedIn = isJust mCookie
              }
      pure $ case mCookie of
        Just cookie -> addHeader cookie resp
        Nothing -> noHeader resp

verifyEmailHandler :: Pool -> VerifyEmailRequest -> Handler LogoutResponse
verifyEmailHandler pool req = do
  let tok = T.strip req.token
  when (T.null tok) $
    throwApiError err400 "INVALID_OR_EXPIRED_TOKEN" "This verification link is invalid or has expired."
  now <- liftIO getCurrentTime
  runDb "AUTH_TOKEN" (consumeVerificationTokenTx (hashToken tok) now pool) >>= \case
    TokenInvalidOrExpired ->
      throwApiError err400 "INVALID_OR_EXPIRED_TOKEN" "This verification link is invalid or has expired."
    TokenConsumed _ -> pure (LogoutResponse True)

resendVerificationHandler :: Pool -> AuthConfig -> EmailEnv -> CurrentUser -> Handler LogoutResponse
resendVerificationHandler pool authCfg emailEnv cu =
  if cu.emailVerified
    then pure (LogoutResponse True)
    else do
      recipient <- resolveUserEmail pool cu.userId cu.username >>= \case
        Just addr -> pure addr
        Nothing ->
          throwApiError
            err422
            "NO_EMAIL_ON_ACCOUNT"
            "Add an email address in your profile before requesting verification."
      now <- liftIO getCurrentTime
      (tok, tokHash) <- liftIO newSessionToken
      let tokRow =
            AuthToken
              { tokenHash = tokHash,
                userId = cu.userId,
                purpose = "email_verification",
                expiresAt = addUTCTime authCfg.verifyTokenTtl now,
                usedAt = Nothing,
                createdAt = now
              }
      runDb "AUTH_TOKEN" (replaceAuthTokenTx cu.userId "email_verification" tokRow now pool)
      _ <- liftIO (sendVerificationEmail emailEnv recipient tok)
      pure (LogoutResponse True)

-- | Always answers 200 { ok: true } for syntactically valid emails so callers
-- cannot enumerate registered addresses.
forgotPasswordHandler :: Pool -> AuthConfig -> EmailEnv -> ForgotPasswordRequest -> Handler LogoutResponse
forgotPasswordHandler pool authCfg emailEnv req = do
  runChecks [emailAddress "email" req.email]
  matches <- runDb "USER" (findEnabledUserForEmail req.email pool)
  case matches of
    [] -> pure ()
    ((u, mProfEmail) : _) -> do
      let recipient =
            if "@" `T.isInfixOf` u.username
              then u.username
              else fromMaybe (T.strip req.email) mProfEmail
      now <- liftIO getCurrentTime
      (tok, tokHash) <- liftIO newSessionToken
      let tokRow =
            AuthToken
              { tokenHash = tokHash,
                userId = u.userId,
                purpose = "password_reset",
                expiresAt = addUTCTime authCfg.resetTokenTtl now,
                usedAt = Nothing,
                createdAt = now
              }
      runDb "AUTH_TOKEN" (replaceAuthTokenTx u.userId "password_reset" tokRow now pool)
      _ <- liftIO (sendPasswordResetEmail emailEnv recipient tok)
      pure ()
  pure (LogoutResponse True)

resetPasswordHandler :: Pool -> EmailEnv -> ResetPasswordRequest -> Handler LogoutResponse
resetPasswordHandler pool emailEnv req = do
  runChecks (resetPasswordChecks req)
  now <- liftIO getCurrentTime
  newHash <- liftIO (hashPassword req.newPassword)
  runDb "AUTH_TOKEN" (resetPasswordTx (hashToken (T.strip req.token)) newHash now pool) >>= \case
    TokenInvalidOrExpired ->
      throwApiError err400 "INVALID_OR_EXPIRED_TOKEN" "This password reset link is invalid or has expired."
    TokenConsumed uid -> do
      notifyPasswordChanged pool emailEnv uid
      pure (LogoutResponse True)

-- | Verifies current password (returning 422 on mismatch rather than 401 so client
-- session-expiry interceptors do not misfire), updates password, revokes every session
-- for the user, and clears the session cookie.
changePasswordHandler ::
  Pool ->
  SessionConfig ->
  EmailEnv ->
  CurrentUser ->
  ChangePasswordRequest ->
  Handler (CookieHeaders LogoutResponse)
changePasswordHandler pool sessCfg emailEnv cu req = do
  runChecks (changePasswordChecks req)
  u <-
    runDb "USER" (findUserById cu.userId pool) >>= \case
      [] -> throwApiError err401 "UNAUTHORIZED" "Sign in to continue."
      (row : _) -> pure row
  when (not (verifyPassword req.currentPassword u.passwordHash)) $
    runChecks [Just ("currentPassword", "Current password is incorrect")]
  when (req.newPassword == req.currentPassword) $
    runChecks [Just ("newPassword", "New password must be different from your current password")]
  newHash <- liftIO (hashPassword req.newPassword)
  _ <- runDb "USER" (changePasswordTx cu.userId newHash pool)
  notifyPasswordChanged pool emailEnv cu.userId
  pure (addHeader (expiredCookie sessCfg) (LogoutResponse True))

-- | Ends the session named by the cookie (if any) and clears the cookie. Never fails
-- for a missing or unknown session, so the client can always sign out.
logoutHandler :: Pool -> SessionConfig -> Maybe Text -> Handler (CookieHeaders LogoutResponse)
logoutHandler pool cfg cookieHeader = do
  case cookieHeader >>= tokenFromCookies . encodeUtf8 of
    Just token -> runDb "SESSION" (deleteSession (hashToken token) pool)
    Nothing -> pure ()
  pure (addHeader (expiredCookie cfg) (LogoutResponse True))

-- | Revokes every active session for the signed-in user and clears the cookie.
logoutAllHandler :: Pool -> SessionConfig -> CurrentUser -> Handler (CookieHeaders LogoutResponse)
logoutAllHandler pool cfg cu = do
  runDb "SESSION" (deleteUserSessions cu.userId pool)
  pure (addHeader (expiredCookie cfg) (LogoutResponse True))

meHandler :: CurrentUser -> Handler UserResponse
meHandler cu =
  pure
    ( UserResponse
        UserDTO
          { key = cu.userId,
            username = cu.username,
            emailVerified = cu.emailVerified
          }
    )

-- | Step 1 of password-confirmed account deletion: verifies password and mints a
-- 5-minute single-use token passed in @X-Delete-Confirmation@ on @DELETE /api/account@.
requestDeleteConfirmationHandler ::
  Pool ->
  AuthConfig ->
  CurrentUser ->
  DeleteConfirmationRequest ->
  Handler DeleteConfirmationResponse
requestDeleteConfirmationHandler pool authCfg cu req = do
  runChecks [requireText "password" 128 req.password]
  u <-
    runDb "USER" (findUserById cu.userId pool) >>= \case
      [] -> throwApiError err401 "UNAUTHORIZED" "Sign in to continue."
      (row : _) -> pure row
  when (not (verifyPassword req.password u.passwordHash)) $
    runChecks [Just ("password", "Password is incorrect")]
  now <- liftIO getCurrentTime
  (tok, tokHash) <- liftIO newSessionToken
  let expAt = addUTCTime authCfg.deleteTokenTtl now
      tokRow =
        AuthToken
          { tokenHash = tokHash,
            userId = cu.userId,
            purpose = "delete_account",
            expiresAt = expAt,
            usedAt = Nothing,
            createdAt = now
          }
  runDb "AUTH_TOKEN" (replaceAuthTokenTx cu.userId "delete_account" tokRow now pool)
  pure DeleteConfirmationResponse {confirmationToken = tok, expiresAt = expAt}

-- | Step 2 of account deletion: consumes @X-Delete-Confirmation@, cascade-deletes
-- every table owned by the user, invalidates all sessions, and clears the cookie.
deleteAccountHandler ::
  Pool ->
  SessionConfig ->
  CurrentUser ->
  Maybe Text ->
  Handler (CookieHeaders LogoutResponse)
deleteAccountHandler pool sessCfg cu mConfirmToken = do
  tok <- case fmap T.strip mConfirmToken of
    Just t | not (T.null t) -> pure t
    _ -> throwApiError err403 "DELETE_CONFIRMATION_REQUIRED" "Confirm your password before deleting your account."
  now <- liftIO getCurrentTime
  runDb "ACCOUNT" (deleteAccountTx cu.userId (hashToken tok) now pool) >>= \case
    TokenInvalidOrExpired ->
      throwApiError err403 "INVALID_DELETE_CONFIRMATION" "Account deletion confirmation is invalid or has expired. Please try again."
    TokenConsumed _ ->
      pure (addHeader (expiredCookie sessCfg) (LogoutResponse True))

-- ------------------------------------------------------------------ Helpers

resolveUserEmail :: Pool -> Text -> Text -> Handler (Maybe Text)
resolveUserEmail pool uid uname
  | "@" `T.isInfixOf` uname = pure (Just uname)
  | otherwise =
      runDb "PROFILE" (findProfile uid pool) >>= \case
        (p : _) | "@" `T.isInfixOf` p.email -> pure (Just (T.strip p.email))
        _ -> pure Nothing

notifyPasswordChanged :: Pool -> EmailEnv -> Text -> Handler ()
notifyPasswordChanged pool emailEnv uid = do
  mUser <- runDb "USER" (findUserById uid pool)
  case mUser of
    (u : _) -> do
      mAddr <- resolveUserEmail pool uid u.username
      case mAddr of
        Just addr -> do
          _ <- liftIO (sendPasswordChangedEmail emailEnv addr)
          pure ()
        Nothing -> pure ()
    [] -> pure ()
