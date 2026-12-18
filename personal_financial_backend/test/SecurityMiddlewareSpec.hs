module SecurityMiddlewareSpec (spec) where

import Data.Aeson (Value (..), decode, object, (.=))
import qualified Data.ByteString as BS
import qualified Data.ByteString.Char8 as BS8
import Data.Maybe (isJust)
import Network.HTTP.Types
import Network.Wai (Application, Request (..), defaultRequest, responseLBS)
import Network.Wai.Test (SRequest (..), SResponse (..), request, runSession, setPath, srequest)
import Test.Hspec

import SecurityMiddleware

okApp :: Application
okApp _ respond =
  respond $ responseLBS status200 [(hContentType, "application/json")] "{\"ok\":true}"

mkReq :: Method -> BS.ByteString -> [Header] -> Request
mkReq m path hdrs =
  let hostVal = lookup hHost hdrs
   in setPath
        (defaultRequest {requestMethod = m, requestHeaders = hdrs, requestHeaderHost = hostVal})
        path

send :: Application -> Method -> BS.ByteString -> [Header] -> IO SResponse
send waiApp m path hdrs =
  runSession (srequest (SRequest (mkReq m path hdrs) "")) waiApp

getReq :: Application -> BS.ByteString -> [Header] -> IO SResponse
getReq waiApp path hdrs =
  runSession (request (mkReq methodGet path hdrs)) waiApp

spec :: Spec
spec = describe "SecurityMiddleware" $ do
  let devCfg = defaultSecurityConfig False []
      prodCfg = defaultSecurityConfig True ["https://finance.wanaka.com.ar"]
      devApp = securityHeadersMiddleware devCfg (csrfOriginMiddleware devCfg okApp)
      prodApp = securityHeadersMiddleware prodCfg (csrfOriginMiddleware prodCfg okApp)

  describe "parseOrigin" $ do
    it "parses HTTP/HTTPS origins, normalizes case and default ports, and strips Referer paths" $ do
      parseOrigin "https://Finance.Wanaka.com.ar" `shouldBe` Just (Origin "https" "finance.wanaka.com.ar" 443)
      parseOrigin "https://finance.wanaka.com.ar:443/overview?tab=1#top"
        `shouldBe` Just (Origin "https" "finance.wanaka.com.ar" 443)
      parseOrigin "http://localhost:5173/login" `shouldBe` Just (Origin "http" "localhost" 5173)
      parseOrigin "http://example.com:80" `shouldBe` Just (Origin "http" "example.com" 80)
      parseOrigin "http://[::1]:4000/api" `shouldBe` Just (Origin "http" "[::1]" 4000)

    it "rejects null, credentials, non-HTTP schemes, and malformed values" $ do
      parseOrigin "null" `shouldBe` Nothing
      parseOrigin "NULL" `shouldBe` Nothing
      parseOrigin "" `shouldBe` Nothing
      parseOrigin "javascript:alert(1)" `shouldBe` Nothing
      parseOrigin "file:///etc/passwd" `shouldBe` Nothing
      parseOrigin "https://user:pass@example.com" `shouldBe` Nothing
      parseOrigin "https://example.com:99999" `shouldBe` Nothing
      parseOrigin "not-a-url" `shouldBe` Nothing

  describe "securityHeadersMiddleware" $ do
    it "attaches XCTO, XFO, Referrer-Policy, Permissions-Policy, and CSP on HTTP without HSTS" $ do
      res <- getReq devApp "/api/health" [(hHost, "localhost:4000")]
      simpleStatus res `shouldBe` status200
      let hdrs = simpleHeaders res
      lookup "X-Content-Type-Options" hdrs `shouldBe` Just "nosniff"
      lookup "X-Frame-Options" hdrs `shouldBe` Just "DENY"
      lookup "Referrer-Policy" hdrs `shouldBe` Just "strict-origin-when-cross-origin"
      lookup "Permissions-Policy" hdrs `shouldSatisfy` isJust
      case lookup "Content-Security-Policy" hdrs of
        Nothing -> expectationFailure "expected Content-Security-Policy header"
        Just csp -> do
          BS8.unpack csp `shouldContain` "default-src 'self'"
          BS8.unpack csp `shouldContain` "script-src 'self'"
          BS8.unpack csp `shouldContain` "frame-ancestors 'none'"
      lookup "Strict-Transport-Security" hdrs `shouldBe` Nothing

    it "adds Strict-Transport-Security when enableHsts is True (HTTPS / SESSION_SECURE_COOKIE=true)" $ do
      res <- getReq prodApp "/api/health" [(hHost, "app.run.app")]
      simpleStatus res `shouldBe` status200
      lookup "Strict-Transport-Security" (simpleHeaders res)
        `shouldBe` Just "max-age=31536000; includeSubDomains"

  describe "csrfOriginMiddleware" $ do
    it "allows safe methods (GET, HEAD) even with a cross-site Origin" $ do
      rGet <- getReq prodApp "/api/assets" [(hHost, "app.run.app"), ("Origin", "https://evil.example")]
      rHead <- send prodApp methodHead "/api/health" [(hHost, "app.run.app"), ("Origin", "https://evil.example")]
      simpleStatus rGet `shouldBe` status200
      simpleStatus rHead `shouldBe` status200

    it "allows mutating requests from same origin (including behind X-Forwarded-Proto/Host)" $ do
      r1 <-
        send
          prodApp
          methodPost
          "/api/expenses"
          [ (hHost, "internal:8080"),
            ("X-Forwarded-Host", "app.run.app"),
            ("X-Forwarded-Proto", "https"),
            ("Origin", "https://app.run.app")
          ]
      simpleStatus r1 `shouldBe` status200

      r2 <-
        send
          prodApp
          methodPut
          "/api/preferences"
          [ (hHost, "app.run.app"),
            ("Referer", "https://app.run.app/profile?tab=prefs")
          ]
      simpleStatus r2 `shouldBe` status200

    it "allows mutating requests from configured allowedOrigins and local Vite dev origin in dev mode" $ do
      rConfigured <-
        send
          prodApp
          methodPatch
          "/api/preferences"
          [(hHost, "backend.run.app"), ("Origin", "https://finance.wanaka.com.ar")]
      simpleStatus rConfigured `shouldBe` status200

      rViteDev <-
        send
          devApp
          methodPost
          "/api/auth/login"
          [(hHost, "localhost:4000"), ("Origin", "http://localhost:5173")]
      simpleStatus rViteDev `shouldBe` status200

      -- Vite localhost:5173 must NOT be allowed in production (enableHsts = True)
      rViteProd <-
        send
          prodApp
          methodPost
          "/api/auth/login"
          [(hHost, "app.run.app"), ("Origin", "http://localhost:5173")]
      simpleStatus rViteProd `shouldBe` status403

    it "allows native mobile/curl mutating requests without Origin, Referer, or cross-site Sec-Fetch-Site" $ do
      rNative <- send prodApp methodPost "/api/expenses" [(hHost, "app.run.app")]
      rSameSite <- send prodApp methodDelete "/api/expenses/1" [(hHost, "app.run.app"), ("Sec-Fetch-Site", "same-origin")]
      simpleStatus rNative `shouldBe` status200
      simpleStatus rSameSite `shouldBe` status200

    it "rejects POST/PUT/PATCH/DELETE with cross-site Origin, Origin: null, bad Referer, or Sec-Fetch-Site: cross-site" $ do
      let expectedBody =
            Just
              ( object
                  [ "errorCode" .= ("CSRF_ORIGIN_MISMATCH" :: String),
                    "errorMessage" .= ("Cross-site request rejected." :: String),
                    "errorDetails" .= Null
                  ] ::
                  Value
              )
          badRequests =
            [ (methodPost, [(hHost, "app.run.app"), ("Origin", "https://evil.example")]),
              (methodPut, [(hHost, "app.run.app"), ("Origin", "http://app.run.app")]), -- scheme downgrade
              (methodPatch, [(hHost, "app.run.app"), ("Origin", "null")]),
              (methodDelete, [(hHost, "app.run.app"), ("Referer", "https://evil.example/form")]),
              (methodPost, [(hHost, "app.run.app"), ("Referer", "not-a-url")]),
              (methodPost, [(hHost, "app.run.app"), ("Sec-Fetch-Site", "cross-site")])
            ]
      mapM_
        ( \(m, hdrs) -> do
            res <- send prodApp m "/api/expenses" hdrs
            simpleStatus res `shouldBe` status403
            decode (simpleBody res) `shouldBe` expectedBody
            -- Security headers still present on CSRF rejections
            lookup "X-Frame-Options" (simpleHeaders res) `shouldBe` Just "DENY"
            lookup "Strict-Transport-Security" (simpleHeaders res)
              `shouldBe` Just "max-age=31536000; includeSubDomains"
        )
        badRequests
