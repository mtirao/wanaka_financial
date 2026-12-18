{-# LANGUAGE FlexibleInstances #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TypeFamilies #-}

-- | Cookie sessions (the token-handler pattern, done in-house).
--
-- Sign-in creates a random 256-bit token. The browser gets it in the httpOnly
-- @wanaka_session@ cookie (SameSite=Lax); the @sessions@ table stores only its
-- SHA-256, with the user and an expiry. Routes marked 'SessionAuth' resolve the
-- cookie to a 'CurrentUser' or answer 401 before the handler runs.
module Session
  ( SessionAuth,
    SessionConfig (..),
    CurrentUser (..),
    cookieName,
    newSessionToken,
    hashToken,
    tokenFromCookies,
    sessionCookie,
    expiredCookie,
    nextSlidingExpiry,
    authHandler,
    runSessionCleanupOnce,
    sessionCleanupLoop,
  )
where

import Control.Concurrent (threadDelay)
import Control.Exception (SomeAsyncException, SomeException, catch, fromException, throwIO)
import Control.Lens ((&), (.~))
import Control.Monad (forever)
import Control.Monad.IO.Class (liftIO)
import Crypto.Hash (Digest, SHA256, hash)
import Crypto.Random (getRandomBytes)
import Data.ByteArray.Encoding (Base (Base64URLUnpadded), convertToBase)
import Data.ByteString (ByteString)
import qualified Data.HashMap.Strict.InsOrd as IOHM
import Data.Maybe (isJust)
import Data.OpenApi
import Data.Text (Text)
import qualified Data.Text as T
import Data.Text.Encoding (decodeUtf8, encodeUtf8)
import qualified Data.Text.IO as TIO
import Data.Time (NominalDiffTime, UTCTime, addUTCTime, diffUTCTime, getCurrentTime)
import Hasql.Pool (Pool)
import Network.HTTP.Types (hCookie)
import Network.Wai (Request, requestHeaders)
import Servant
import Servant.OpenApi (HasOpenApi (..))
import Servant.Server.Experimental.Auth (AuthHandler, AuthServerData, mkAuthHandler)
import System.IO (stderr)
import Web.Cookie

import ApiError (throwApiError)
import DbRun (runDb)
import SessionRepo (deleteExpiredAuthTokens, deleteExpiredSessions, extendSessionExpiry, findActiveSession)
import Tables (Session (..), User (..))

-- | Combinator for routes that need a signed-in user.
type SessionAuth = AuthProtect "session"

type instance AuthServerData SessionAuth = CurrentUser

data SessionConfig = SessionConfig
  { ttl :: NominalDiffTime, -- ^ sign-in without "remember me" (browser-session cookie)
    rememberTtl :: NominalDiffTime, -- ^ sign-in with "remember me" (persistent cookie)
    secureCookie :: Bool, -- ^ add the Secure attribute (HTTPS deployments)
    slidingExpiry :: Bool, -- ^ extend expires_at once past halfway through TTL
    cleanupIntervalSeconds :: Int -- ^ periodic expired session/token cleanup interval (<= 0 disables)
  }

-- | The signed-in user, resolved from the session cookie.
data CurrentUser = CurrentUser
  { userId :: Text,
    username :: Text,
    emailVerified :: Bool,
    tokenHash :: Text
  }

cookieName :: ByteString
cookieName = "wanaka_session"

-- | A fresh random token (for the cookie) and its hash (for the database).
newSessionToken :: IO (Text, Text)
newSessionToken = do
  bytes :: ByteString <- getRandomBytes 32
  let token = decodeUtf8 (convertToBase Base64URLUnpadded bytes)
  pure (token, hashToken token)

-- | Hex SHA-256: a leaked sessions table can't be replayed as cookies.
hashToken :: Text -> Text
hashToken token = T.pack (show (hash (encodeUtf8 token) :: Digest SHA256))

-- | The session token from a raw @Cookie@ header, if present and non-empty.
tokenFromCookies :: ByteString -> Maybe Text
tokenFromCookies header = case lookup cookieName (parseCookies header) of
  Just v | v /= "" -> Just (decodeUtf8 v)
  _ -> Nothing

-- | The cookie set at sign-in. Without "remember me" it has no Max-Age, so the
-- browser drops it when it closes; the server expiry applies either way.
sessionCookie :: SessionConfig -> Bool -> Text -> SetCookie
sessionCookie cfg remember token =
  (baseCookie cfg)
    { setCookieValue = encodeUtf8 token,
      setCookieMaxAge = if remember then Just (realToFrac cfg.rememberTtl) else Nothing
    }

-- | Clears the cookie (sign-out).
expiredCookie :: SessionConfig -> SetCookie
expiredCookie cfg = (baseCookie cfg) {setCookieValue = "", setCookieMaxAge = Just 0}

baseCookie :: SessionConfig -> SetCookie
baseCookie cfg =
  defaultSetCookie
    { setCookieName = cookieName,
      setCookiePath = Just "/",
      setCookieHttpOnly = True,
      setCookieSameSite = Just sameSiteLax,
      setCookieSecure = cfg.secureCookie
    }

-- | Throttled sliding session expiry calculation.
-- Extends a browser session to @now + ttl@ once fewer than @ttl / 2@ seconds remain,
-- and extends a persistent ("remember me") session to @now + rememberTtl@ once fewer
-- than @rememberTtl / 2@ seconds remain. Returns 'Nothing' when sliding is disabled,
-- the session has already expired, or enough lifetime remains (avoiding DB writes on
-- every request).
nextSlidingExpiry :: SessionConfig -> UTCTime -> UTCTime -> Maybe UTCTime
nextSlidingExpiry cfg now currentExpiresAt
  | not cfg.slidingExpiry = Nothing
  | remaining <= 0 = Nothing
  | remaining > cfg.ttl =
      if remaining < cfg.rememberTtl / 2
        then Just (addUTCTime cfg.rememberTtl now)
        else Nothing
  | otherwise =
      if remaining < cfg.ttl / 2
        then Just (addUTCTime cfg.ttl now)
        else Nothing
  where
    remaining = diffUTCTime currentExpiresAt now

authHandler :: SessionConfig -> Pool -> AuthHandler Request CurrentUser
authHandler cfg pool = mkAuthHandler $ \req -> do
  token <- maybe unauthorized pure (lookup hCookie (requestHeaders req) >>= tokenFromCookies)
  now <- liftIO getCurrentTime
  let h = hashToken token
  runDb "SESSION" (findActiveSession h now pool) >>= \case
    ((sess, u) : _) -> do
      case nextSlidingExpiry cfg now sess.expiresAt of
        Nothing -> pure ()
        Just newExp ->
          liftIO $
            extendSessionExpiry h newExp pool >>= \case
              Right () -> pure ()
              Left err -> TIO.hPutStrLn stderr ("[session] sliding expiry update failed: " <> T.pack (show err))
      pure
        CurrentUser
          { userId = u.userId,
            username = u.username,
            emailVerified = isJust u.emailVerifiedAt,
            tokenHash = h
          }
    [] -> unauthorized
  where
    unauthorized = throwApiError err401 "UNAUTHORIZED" "Sign in to continue."

-- | Prune expired sessions and expired auth tokens once (best-effort, logs on error).
runSessionCleanupOnce :: Pool -> IO ()
runSessionCleanupOnce pool =
  sweep `catch` \(e :: SomeException) ->
    case fromException e :: Maybe SomeAsyncException of
      Just asyncEx -> throwIO asyncEx
      Nothing -> TIO.hPutStrLn stderr ("[session] cleanup sweep failed: " <> T.pack (show e))
  where
    sweep = do
      now <- getCurrentTime
      deleteExpiredSessions now pool >>= \case
        Right () -> pure ()
        Left err -> TIO.hPutStrLn stderr ("[session] expired session cleanup failed: " <> T.pack (show err))
      deleteExpiredAuthTokens now pool >>= \case
        Right () -> pure ()
        Left err -> TIO.hPutStrLn stderr ("[session] expired auth token cleanup failed: " <> T.pack (show err))

-- | Background loop pruning expired sessions and auth tokens on startup and every
-- @intervalSeconds@ thereafter. Intended to be run inside @withAsync@.
sessionCleanupLoop :: Pool -> Int -> IO ()
sessionCleanupLoop pool intervalSeconds
  | intervalSeconds <= 0 = pure ()
  | otherwise = forever $ do
      runSessionCleanupOnce pool
      sleepSeconds intervalSeconds
  where
    -- Sleep in chunks of at most 600s to stay safe against 32-bit Int microsecond overflow.
    sleepSeconds :: Int -> IO ()
    sleepSeconds n
      | n <= 0 = pure ()
      | otherwise = do
          let chunk = min 600 n
          threadDelay (chunk * 1000000)
          sleepSeconds (n - chunk)

-- | OpenAPI: routes under 'SessionAuth' need the session cookie.
instance (HasOpenApi sub) => HasOpenApi (AuthProtect "session" :> sub) where
  toOpenApi _ =
    toOpenApi (Proxy :: Proxy sub)
      & components . securitySchemes
        .~ SecurityDefinitions
          ( IOHM.fromList
              [ ( "sessionCookie",
                  SecurityScheme
                    (SecuritySchemeApiKey (ApiKeyParams "wanaka_session" ApiKeyCookie))
                    (Just "httpOnly session cookie set by POST /api/auth/login")
                )
              ]
          )
      & allOperations . security .~ [SecurityRequirement (IOHM.fromList [("sessionCookie", [])])]
