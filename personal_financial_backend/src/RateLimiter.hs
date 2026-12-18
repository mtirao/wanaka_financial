-- | Lock-free in-memory sliding-window rate limiter, multi-window quota tracker,
-- and WAI middleware for rate-limiting public authentication endpoints by IP.
module RateLimiter
  ( RateLimitRule (..),
    RateLimitDecision (..),
    RateLimiter,
    newRateLimiter,
    checkRateLimit,
    checkRateLimitAt,
    isLimitExceeded,
    isLimitExceededAt,
    recordHit,
    recordHitAt,
    resetKey,
    checkMultiWindowCount,
    checkMultiWindowCountAt,
    -- * Auth rate-limit config & middleware
    RateLimitConfig (..),
    defaultRateLimitConfig,
    RateLimitEnv (..),
    newRateLimitEnv,
    newStubRateLimitEnv,
    clientIpFromRequest,
    authRateLimitMiddleware,
  )
where

import Data.Aeson (object, (.=))
import qualified Data.ByteString.Char8 as BS8
import Data.IORef (IORef, atomicModifyIORef', newIORef)
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as T
import Data.Text.Encoding (decodeUtf8With)
import Data.Text.Encoding.Error (lenientDecode)
import Data.Time (NominalDiffTime, UTCTime, addUTCTime, diffUTCTime, getCurrentTime)
import Network.HTTP.Types (HeaderName, methodPost, status429)
import Network.Wai (Middleware, Request, pathInfo, remoteHost, requestHeaders, requestMethod)

import ApiError (jsonErrorResponseWithDetails)

data RateLimitRule = RateLimitRule
  { maxRequests :: Int,
    windowSeconds :: NominalDiffTime
  }
  deriving stock (Eq, Show)

data RateLimitDecision
  = RateLimitAllowed {remaining :: Int}
  | RateLimitExceeded {retryAfterSeconds :: Int}
  deriving stock (Eq, Show)

-- | Sliding-window hit store mapping keys to oldest-first hit timestamps.
newtype RateLimiter = RateLimiter (IORef (Map Text [UTCTime]))

maxTrackedKeys :: Int
maxTrackedKeys = 10000

newRateLimiter :: IO RateLimiter
newRateLimiter = RateLimiter <$> newIORef Map.empty

checkRateLimit :: RateLimiter -> Text -> RateLimitRule -> IO RateLimitDecision
checkRateLimit rl key rule = do
  now <- getCurrentTime
  checkRateLimitAt now rl key rule

checkRateLimitAt :: UTCTime -> RateLimiter -> Text -> RateLimitRule -> IO RateLimitDecision
checkRateLimitAt now rl key rule =
  checkMultiWindowCountAt now rl key [rule] 1

isLimitExceeded :: RateLimiter -> Text -> RateLimitRule -> IO RateLimitDecision
isLimitExceeded rl key rule = do
  now <- getCurrentTime
  isLimitExceededAt now rl key rule

-- | Read-only check against a single sliding window (does not record a hit).
isLimitExceededAt :: UTCTime -> RateLimiter -> Text -> RateLimitRule -> IO RateLimitDecision
isLimitExceededAt now (RateLimiter ref) key rule
  | rule.maxRequests <= 0 || rule.windowSeconds <= 0 = pure (RateLimitAllowed maxBound)
  | otherwise =
      atomicModifyIORef' ref $ \m ->
        let active = filter (isWithin now rule.windowSeconds) (Map.findWithDefault [] key m)
            m' =
              if null active
                then Map.delete key m
                else Map.insert key active m
         in case active of
              (oldest : _)
                | length active >= rule.maxRequests ->
                    (m', RateLimitExceeded (retrySeconds now rule.windowSeconds oldest))
              _ ->
                (m', RateLimitAllowed (rule.maxRequests - length active))

recordHit :: RateLimiter -> Text -> NominalDiffTime -> IO ()
recordHit rl key windowSecs = do
  now <- getCurrentTime
  recordHitAt now rl key windowSecs

-- | Record one event timestamp for @key@ (e.g. a failed login attempt).
recordHitAt :: UTCTime -> RateLimiter -> Text -> NominalDiffTime -> IO ()
recordHitAt now (RateLimiter ref) key windowSecs
  | windowSecs <= 0 = pure ()
  | otherwise =
      atomicModifyIORef' ref $ \m ->
        let active = filter (isWithin now windowSecs) (Map.findWithDefault [] key m)
            updated = Map.insert key (active ++ [now]) m
            pruned = pruneIfOversized now windowSecs updated
         in (pruned, ())

resetKey :: RateLimiter -> Text -> IO ()
resetKey (RateLimiter ref) key =
  atomicModifyIORef' ref (\m -> (Map.delete key m, ()))

checkMultiWindowCount :: RateLimiter -> Text -> [RateLimitRule] -> Int -> IO RateLimitDecision
checkMultiWindowCount rl key rules cost = do
  now <- getCurrentTime
  checkMultiWindowCountAt now rl key rules cost

-- | Atomically check multiple sliding windows (e.g. hourly + daily) for @cost@ units.
-- Only records the hits if every active window has capacity.
checkMultiWindowCountAt ::
  UTCTime ->
  RateLimiter ->
  Text ->
  [RateLimitRule] ->
  Int ->
  IO RateLimitDecision
checkMultiWindowCountAt now (RateLimiter ref) key rules cost =
  let activeRules = filter (\r -> r.maxRequests > 0 && r.windowSeconds > 0) rules
   in if cost <= 0 || null activeRules
        then pure (RateLimitAllowed maxBound)
        else
          let maxWin = maximum (map (.windowSeconds) activeRules)
           in atomicModifyIORef' ref $ \m ->
                let existing = filter (isWithin now maxWin) (Map.findWithDefault [] key m)
                    violations =
                      [ violationRetry now r inWin cost
                      | r <- activeRules,
                        let inWin = filter (isWithin now r.windowSeconds) existing,
                        length inWin + cost > r.maxRequests
                      ]
                 in case violations of
                      (_ : _) ->
                        let m' = if null existing then Map.delete key m else Map.insert key existing m
                         in (m', RateLimitExceeded (maximum violations))
                      [] ->
                        let nextList = existing ++ replicate cost now
                            updated = Map.insert key nextList m
                            pruned = pruneIfOversized now maxWin updated
                            minRem =
                              minimum
                                [ r.maxRequests
                                    - length (filter (isWithin now r.windowSeconds) existing)
                                    - cost
                                | r <- activeRules
                                ]
                         in (pruned, RateLimitAllowed (max 0 minRem))

isWithin :: UTCTime -> NominalDiffTime -> UTCTime -> Bool
isWithin now win ts = diffUTCTime now ts < win

retrySeconds :: UTCTime -> NominalDiffTime -> UTCTime -> Int
retrySeconds now win oldest =
  max 1 (ceiling (diffUTCTime (addUTCTime win oldest) now))

violationRetry :: UTCTime -> RateLimitRule -> [UTCTime] -> Int -> Int
violationRetry now rule inWin cost
  | cost > rule.maxRequests = max 1 (ceiling rule.windowSeconds)
  | otherwise =
      let needed = length inWin + cost - rule.maxRequests
       in case drop (needed - 1) inWin of
            (tExp : _) -> retrySeconds now rule.windowSeconds tExp
            [] -> max 1 (ceiling rule.windowSeconds)

pruneIfOversized :: UTCTime -> NominalDiffTime -> Map Text [UTCTime] -> Map Text [UTCTime]
pruneIfOversized now maxWin m
  | Map.size m <= maxTrackedKeys = m
  | otherwise = Map.filter (not . null) (Map.map (filter (isWithin now maxWin)) m)

-- ---------------------------------------------------- Auth Rate-Limit Config

data RateLimitConfig = RateLimitConfig
  { rateLimitEnabled :: Bool,
    authWindowSeconds :: Int,
    loginIpMax :: Int,
    loginAccountMax :: Int,
    registerIpMax :: Int,
    passwordResetIpMax :: Int,
    verifyEmailIpMax :: Int
  }
  deriving stock (Eq, Show)

defaultRateLimitConfig :: RateLimitConfig
defaultRateLimitConfig =
  RateLimitConfig
    { rateLimitEnabled = True,
      authWindowSeconds = 900,
      loginIpMax = 30,
      loginAccountMax = 10,
      registerIpMax = 10,
      passwordResetIpMax = 5,
      verifyEmailIpMax = 15
    }

data RateLimitEnv = RateLimitEnv
  { rateLimitConfig :: RateLimitConfig,
    ipLimiter :: RateLimiter,
    accountLimiter :: RateLimiter,
    nowFn :: IO UTCTime
  }

newRateLimitEnv :: RateLimitConfig -> IO RateLimitEnv
newRateLimitEnv cfg = newStubRateLimitEnv cfg getCurrentTime

newStubRateLimitEnv :: RateLimitConfig -> IO UTCTime -> IO RateLimitEnv
newStubRateLimitEnv cfg clock = do
  ipLim <- newRateLimiter
  acctLim <- newRateLimiter
  pure
    RateLimitEnv
      { rateLimitConfig = cfg,
        ipLimiter = ipLim,
        accountLimiter = acctLim,
        nowFn = clock
      }

-- | Extract client IP from @X-Forwarded-For@ (first entry behind Cloud Run / reverse
-- proxies), falling back to WAI's @remoteHost@ without the ephemeral port.
clientIpFromRequest :: Request -> Text
clientIpFromRequest req =
  case lookup hXForwardedFor (requestHeaders req) of
    Just raw ->
      let firstHop = T.strip (T.takeWhile (/= ',') (decodeUtf8With lenientDecode raw))
       in if T.null firstHop then fallbackHost else firstHop
    Nothing -> fallbackHost
  where
    fallbackHost = stripSockPort (T.pack (show (remoteHost req)))

    stripSockPort :: Text -> Text
    stripSockPort s
      | "[" `T.isPrefixOf` s =
          let (inside, _) = T.breakOn "]" (T.drop 1 s)
           in if T.null inside then s else inside
      | otherwise =
          case T.breakOn ":" s of
            (ip, rest) | not (T.null ip) && not (T.null rest) -> ip
            _ -> s

hXForwardedFor :: HeaderName
hXForwardedFor = "X-Forwarded-For"

-- | Per-IP rate-limiting middleware for public authentication POST routes.
authRateLimitMiddleware :: RateLimitEnv -> Middleware
authRateLimitMiddleware env innerApp req respond
  | not env.rateLimitConfig.rateLimitEnabled = innerApp req respond
  | requestMethod req /= methodPost = innerApp req respond
  | otherwise =
      case authRouteRule env.rateLimitConfig (pathInfo req) of
        Nothing -> innerApp req respond
        Just (bucket, rule) -> do
          now <- env.nowFn
          let ip = clientIpFromRequest req
              key = bucket <> ":" <> ip
          checkRateLimitAt now env.ipLimiter key rule >>= \case
            RateLimitAllowed _ -> innerApp req respond
            RateLimitExceeded retrySecs ->
              respond $
                jsonErrorResponseWithDetails
                  status429
                  [("Retry-After", BS8.pack (show retrySecs))]
                  "RATE_LIMITED"
                  "Too many requests. Please try again later."
                  (Just (object ["retryAfterSeconds" .= retrySecs]))

authRouteRule :: RateLimitConfig -> [Text] -> Maybe (Text, RateLimitRule)
authRouteRule cfg segs =
  let win = fromIntegral (max 1 cfg.authWindowSeconds)
      mk name limit
        | limit <= 0 = Nothing
        | otherwise = Just (name, RateLimitRule limit win)
   in case segs of
        ["api", "auth", "login"] -> mk "auth-login-ip" cfg.loginIpMax
        ["api", "auth", "register"] -> mk "auth-register-ip" cfg.registerIpMax
        ["api", "auth", "forgot-password"] -> mk "auth-pwreset-ip" cfg.passwordResetIpMax
        ["api", "auth", "reset-password"] -> mk "auth-pwreset-ip" cfg.passwordResetIpMax
        ["api", "auth", "verify-email"] -> mk "auth-verify-ip" cfg.verifyEmailIpMax
        _ -> Nothing
