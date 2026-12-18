module RateLimiterSpec (spec) where

import Data.Aeson (Value (..), decode)
import qualified Data.Aeson.KeyMap as KM
import qualified Data.ByteString as BS
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.Maybe (isJust)
import Data.Time (UTCTime (..), addUTCTime, fromGregorian)
import Network.HTTP.Types
import Network.Wai (Application, Request (..), defaultRequest, responseLBS)
import Network.Wai.Test (SRequest (..), SResponse (..), runSession, setPath, srequest)
import Test.Hspec

import RateLimiter
import SecurityMiddleware (defaultSecurityConfig, securityHeadersMiddleware)

okApp :: Application
okApp _ respond =
  respond $ responseLBS status200 [(hContentType, "application/json")] "{\"ok\":true}"

mkPost :: BS.ByteString -> [Header] -> Request
mkPost path hdrs =
  setPath (defaultRequest {requestMethod = methodPost, requestHeaders = hdrs}) path

postReq :: Application -> BS.ByteString -> [Header] -> IO SResponse
postReq waiApp path hdrs =
  runSession (srequest (SRequest (mkPost path hdrs) "")) waiApp

spec :: Spec
spec = describe "RateLimiter" $ do
  let t0 = UTCTime (fromGregorian 2026 12 18) 36000

  describe "sliding-window core" $ do
    it "allows up to maxRequests within the window, then returns RateLimitExceeded with Retry-After, and recovers after expiry" $ do
      rl <- newRateLimiter
      let rule = RateLimitRule {maxRequests = 2, windowSeconds = 60}
      checkRateLimitAt t0 rl "k1" rule `shouldReturn` RateLimitAllowed 1
      checkRateLimitAt (addUTCTime 10 t0) rl "k1" rule `shouldReturn` RateLimitAllowed 0
      checkRateLimitAt (addUTCTime 20 t0) rl "k1" rule `shouldReturn` RateLimitExceeded 40
      -- After t0 + 60, the first hit expires and a new request succeeds
      checkRateLimitAt (addUTCTime 61 t0) rl "k1" rule `shouldReturn` RateLimitAllowed 0
      -- Reset clears all history
      resetKey rl "k1"
      checkRateLimitAt (addUTCTime 62 t0) rl "k1" rule `shouldReturn` RateLimitAllowed 1

    it "checks multi-window hourly and daily quotas atomically without partial consumption" $ do
      rl <- newRateLimiter
      let rules =
            [ RateLimitRule {maxRequests = 2, windowSeconds = 3600},
              RateLimitRule {maxRequests = 3, windowSeconds = 86400}
            ]
      -- Consume 2 in hour 1
      checkMultiWindowCountAt t0 rl "u1" rules 2 `shouldReturn` RateLimitAllowed 0
      -- 3rd in hour 1 exceeds hourly limit (daily still has 1 left)
      checkMultiWindowCountAt (addUTCTime 100 t0) rl "u1" rules 1 `shouldReturn` RateLimitExceeded 3500
      -- Hour 2: hourly resets, 1 remaining in daily window; requesting 2 fails atomically without consuming the last slot
      checkMultiWindowCountAt (addUTCTime 3700 t0) rl "u1" rules 2 `shouldReturn` RateLimitExceeded 82700
      -- Requesting 1 succeeds (daily slot was preserved!)
      checkMultiWindowCountAt (addUTCTime 3700 t0) rl "u1" rules 1 `shouldReturn` RateLimitAllowed 0
      -- Now daily limit (3) is reached even in hour 3
      checkMultiWindowCountAt (addUTCTime 7400 t0) rl "u1" rules 1 `shouldReturn` RateLimitExceeded 79000

    it "supports peek-before-record (isLimitExceededAt + recordHitAt) for brute-force protection" $ do
      rl <- newRateLimiter
      let rule = RateLimitRule {maxRequests = 2, windowSeconds = 900}
      isLimitExceededAt t0 rl "acct:alice" rule `shouldReturn` RateLimitAllowed 2
      recordHitAt t0 rl "acct:alice" 900
      recordHitAt (addUTCTime 5 t0) rl "acct:alice" 900
      isLimitExceededAt (addUTCTime 10 t0) rl "acct:alice" rule `shouldReturn` RateLimitExceeded 890
      resetKey rl "acct:alice"
      isLimitExceededAt (addUTCTime 11 t0) rl "acct:alice" rule `shouldReturn` RateLimitAllowed 2

  describe "clientIpFromRequest" $ do
    it "prefers the first hop of X-Forwarded-For over remoteHost" $ do
      let req = mkPost "/api/auth/login" [("X-Forwarded-For", "203.0.113.9, 10.0.0.1")]
      clientIpFromRequest req `shouldBe` "203.0.113.9"

  describe "authRateLimitMiddleware" $ do
    it "enforces per-IP limits on /api/auth/login and /api/auth/forgot-password with 429 RATE_LIMITED + Retry-After" $ do
      clockRef <- newIORef t0
      let cfg =
            defaultRateLimitConfig
              { authWindowSeconds = 60,
                loginIpMax = 2,
                passwordResetIpMax = 1
              }
      rlEnv <- newStubRateLimitEnv cfg (readIORef clockRef)
      let waiApp =
            securityHeadersMiddleware (defaultSecurityConfig False []) $
              authRateLimitMiddleware rlEnv okApp
          ipA = [("X-Forwarded-For", "198.51.100.10")]
          ipB = [("X-Forwarded-For", "198.51.100.20")]

      -- IP A: 2 allowed, 3rd returns 429 RATE_LIMITED + Retry-After + security headers
      (simpleStatus <$> postReq waiApp "/api/auth/login" ipA) `shouldReturn` status200
      (simpleStatus <$> postReq waiApp "/api/auth/login" ipA) `shouldReturn` status200
      rBlocked <- postReq waiApp "/api/auth/login" ipA
      simpleStatus rBlocked `shouldBe` status429
      lookup "Retry-After" (simpleHeaders rBlocked) `shouldBe` Just "60"
      lookup "X-Frame-Options" (simpleHeaders rBlocked) `shouldBe` Just "DENY"
      case decode (simpleBody rBlocked) of
        Just (Object o) -> do
          KM.lookup "errorCode" o `shouldBe` Just (String "RATE_LIMITED")
          KM.lookup "errorDetails" o `shouldSatisfy` isJust
        _ -> expectationFailure "expected JSON ApiError body"

      -- IP B is completely unaffected
      (simpleStatus <$> postReq waiApp "/api/auth/login" ipB) `shouldReturn` status200

      -- Forgot password has its own bucket (1 allowed, 2nd blocked)
      (simpleStatus <$> postReq waiApp "/api/auth/forgot-password" ipB) `shouldReturn` status200
      (simpleStatus <$> postReq waiApp "/api/auth/forgot-password" ipB) `shouldReturn` status429

      -- Advancing past the window restores IP A
      writeIORef clockRef (addUTCTime 61 t0)
      (simpleStatus <$> postReq waiApp "/api/auth/login" ipA) `shouldReturn` status200
