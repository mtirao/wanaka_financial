module ServerSpec (spec) where

import Control.Exception (bracket)
import Data.Aeson (Value (..), decode, object, (.=))
import qualified Data.Aeson.KeyMap as KM
import qualified Data.ByteString as BS
import qualified Data.ByteString.Lazy as BL
import Data.Maybe (isJust)
import qualified Hasql.Connection.Setting as Setting
import qualified Hasql.Connection.Setting.Connection as ConnSetting
import qualified Hasql.Pool as P
import qualified Hasql.Pool.Config as PoolConfig
import Network.HTTP.Types
import Network.Wai (Application, Request (..), defaultRequest)
import Network.Wai.Test (SRequest (..), SResponse (..), request, runSession, setPath, srequest)
import System.Directory (createDirectoryIfMissing, getTemporaryDirectory, removePathForcibly)
import System.FilePath ((</>))
import Test.Hspec
import Web.Cookie (SetCookie (..), parseSetCookie, sameSiteLax)

import AuthController (defaultAuthConfig)
import EmailService (EmailEnv, defaultEmailConfig, newStubEmailEnv)
import EquityService (EquityEnv, defaultEquityConfig, newStubEquityEnv)
import FxService (FxEnv, newStaticFxEnv)
import RateLimiter (RateLimitConfig (..), RateLimitEnv, defaultRateLimitConfig, newRateLimitEnv)
import Server (appWithStaticWithoutLogging, appWithoutLogging)
import Session (SessionConfig (..))

withTestDeps :: ((P.Pool, RateLimitEnv, EmailEnv, EquityEnv, FxEnv) -> IO a) -> IO a
withTestDeps action =
  bracket acquirePool P.release $ \pool -> do
    rlEnv <- newRateLimitEnv defaultRateLimitConfig
    emailEnv <- newStubEmailEnv defaultEmailConfig (\_ -> pure (Right ()))
    eqEnv <-
      newStubEquityEnv
        defaultEquityConfig
        (\_ _ _ -> pure (Left "stub"))
        (\_ _ _ -> pure (Right Nothing))
        (\_ -> pure Nothing)
    fxEnv <- newStaticFxEnv
    action (pool, rlEnv, emailEnv, eqEnv, fxEnv)
  where
    acquirePool =
      P.acquire $
        PoolConfig.settings
          [ PoolConfig.size 1,
            PoolConfig.acquisitionTimeout 1,
            PoolConfig.staticConnectionSettings
              [Setting.connection (ConnSetting.string "host='127.0.0.1' port='1' dbname='unused'")]
          ]

mkReq :: Method -> BS.ByteString -> [Header] -> Request
mkReq m path hdrs =
  setPath (defaultRequest {requestMethod = m, requestHeaders = hdrs}) path

send :: Application -> Method -> BS.ByteString -> [Header] -> BL.ByteString -> IO SResponse
send waiApp m path hdrs body =
  runSession (srequest (SRequest (mkReq m path hdrs) body)) waiApp

getReq :: Application -> BS.ByteString -> [Header] -> IO SResponse
getReq waiApp path hdrs =
  runSession (request (mkReq methodGet path hdrs)) waiApp

spec :: Spec
spec = around withTestDeps $ describe "Server WAI application" $ do
  let cfg =
        SessionConfig
          { ttl = 3600,
            rememberTtl = 30 * 86400,
            secureCookie = False,
            slidingExpiry = True,
            cleanupIntervalSeconds = 3600
          }
      secureCfg = cfg {secureCookie = True}
      authCfg = defaultAuthConfig

  describe "public endpoints" $ do
    it "GET /api/health returns 200 {\"status\":\"ok\"}" $ \(pool, rlEnv, emailEnv, eqEnv, fxEnv) -> do
      res <- getReq (appWithoutLogging cfg authCfg rlEnv emailEnv eqEnv fxEnv pool) "/api/health" []
      simpleStatus res `shouldBe` status200
      decode (simpleBody res) `shouldBe` Just (object ["status" .= ("ok" :: String)] :: Value)

    it "GET /api/auth/config returns 200 with registrationMode and emailVerificationRequired" $ \(pool, rlEnv, emailEnv, eqEnv, fxEnv) -> do
      res <- getReq (appWithoutLogging cfg authCfg rlEnv emailEnv eqEnv fxEnv pool) "/api/auth/config" []
      simpleStatus res `shouldBe` status200
      decode (simpleBody res)
        `shouldBe` Just (object ["registrationMode" .= ("invite" :: String), "emailVerificationRequired" .= False] :: Value)

    it "GET /api/openapi.json returns 200 with a valid JSON OpenAPI spec" $ \(pool, rlEnv, emailEnv, eqEnv, fxEnv) -> do
      res <- getReq (appWithoutLogging cfg authCfg rlEnv emailEnv eqEnv fxEnv pool) "/api/openapi.json" []
      simpleStatus res `shouldBe` status200
      (decode (simpleBody res) :: Maybe Value) `shouldSatisfy` isJust

    it "POST /api/auth/logout without a cookie returns 200 {ok:true} and clears wanaka_session" $ \(pool, rlEnv, emailEnv, eqEnv, fxEnv) -> do
      res <- send (appWithoutLogging secureCfg authCfg rlEnv emailEnv eqEnv fxEnv pool) methodPost "/api/auth/logout" [] ""
      simpleStatus res `shouldBe` status200
      decode (simpleBody res) `shouldBe` Just (object ["ok" .= True] :: Value)
      case lookup "Set-Cookie" (simpleHeaders res) of
        Nothing -> expectationFailure "expected Set-Cookie header"
        Just raw -> do
          let sc = parseSetCookie raw
          setCookieName sc `shouldBe` "wanaka_session"
          setCookieValue sc `shouldBe` ""
          setCookieMaxAge sc `shouldBe` Just 0
          setCookiePath sc `shouldBe` Just "/"
          setCookieHttpOnly sc `shouldBe` True
          setCookieSameSite sc `shouldBe` Just sameSiteLax
          setCookieSecure sc `shouldBe` True

  describe "error formatters and jsonErrorMiddleware" $ do
    it "returns 404 ROUTE_NOT_FOUND JSON envelope for unknown paths" $ \(pool, rlEnv, emailEnv, eqEnv, fxEnv) -> do
      res <- getReq (appWithoutLogging cfg authCfg rlEnv emailEnv eqEnv fxEnv pool) "/api/no-such-route" []
      simpleStatus res `shouldBe` status404
      lookup hContentType (simpleHeaders res) `shouldBe` Just "application/json;charset=utf-8"
      decode (simpleBody res)
        `shouldBe` Just
          ( object
              [ "errorCode" .= ("ROUTE_NOT_FOUND" :: String),
                "errorMessage" .= ("The requested endpoint does not exist." :: String),
                "errorDetails" .= Null
              ] ::
              Value
          )

    it "returns 405 METHOD_NOT_ALLOWED JSON envelope for wrong HTTP method" $ \(pool, rlEnv, emailEnv, eqEnv, fxEnv) -> do
      res <- send (appWithoutLogging cfg authCfg rlEnv emailEnv eqEnv fxEnv pool) methodDelete "/api/health" [] ""
      simpleStatus res `shouldBe` status405
      lookup hContentType (simpleHeaders res) `shouldBe` Just "application/json;charset=utf-8"
      decode (simpleBody res)
        `shouldBe` Just
          ( object
              [ "errorCode" .= ("METHOD_NOT_ALLOWED" :: String),
                "errorMessage" .= ("Method Not Allowed" :: String),
                "errorDetails" .= Null
              ] ::
              Value
          )

    it "returns 400 INVALID_REQUEST_BODY for malformed JSON on POST /api/auth/login" $ \(pool, rlEnv, emailEnv, eqEnv, fxEnv) -> do
      res <- send (appWithoutLogging cfg authCfg rlEnv emailEnv eqEnv fxEnv pool) methodPost "/api/auth/login" [(hContentType, "application/json")] "{bad"
      simpleStatus res `shouldBe` status400
      lookup hContentType (simpleHeaders res) `shouldBe` Just "application/json;charset=utf-8"
      case decode (simpleBody res) of
        Just (Object o) -> do
          KM.lookup "errorCode" o `shouldBe` Just (String "INVALID_REQUEST_BODY")
          KM.lookup "errorDetails" o `shouldSatisfy` isJust
        _ -> expectationFailure "expected JSON ApiError object"

    it "returns 415 UNSUPPORTED_MEDIA_TYPE JSON envelope when Content-Type is not JSON" $ \(pool, rlEnv, emailEnv, eqEnv, fxEnv) -> do
      res <- send (appWithoutLogging cfg authCfg rlEnv emailEnv eqEnv fxEnv pool) methodPost "/api/auth/login" [(hContentType, "text/plain")] "hi"
      simpleStatus res `shouldBe` status415
      lookup hContentType (simpleHeaders res) `shouldBe` Just "application/json;charset=utf-8"
      decode (simpleBody res)
        `shouldBe` Just
          ( object
              [ "errorCode" .= ("UNSUPPORTED_MEDIA_TYPE" :: String),
                "errorMessage" .= ("Unsupported Media Type" :: String),
                "errorDetails" .= Null
              ] ::
              Value
          )

  describe "auth validation and SessionAuth protection (without DB)" $ do
    it "returns 401 INVALID_CREDENTIALS when username/email are blank or password is empty" $ \(pool, rlEnv, emailEnv, eqEnv, fxEnv) -> do
      let app' = appWithoutLogging cfg authCfg rlEnv emailEnv eqEnv fxEnv pool
          hdrs = [(hContentType, "application/json")]
      r1 <- send app' methodPost "/api/auth/login" hdrs "{\"username\":\"   \",\"password\":\"secret\"}"
      r2 <- send app' methodPost "/api/auth/login" hdrs "{\"username\":\"alice\",\"password\":\"\"}"
      r3 <- send app' methodPost "/api/auth/login" hdrs "{\"password\":\"secret\"}"
      mapM_
        ( \r -> do
            simpleStatus r `shouldBe` status401
            decode (simpleBody r)
              `shouldBe` Just
                ( object
                    [ "errorCode" .= ("INVALID_CREDENTIALS" :: String),
                      "errorMessage" .= ("Username or password is incorrect." :: String),
                      "errorDetails" .= Null
                    ] ::
                    Value
                )
        )
        [r1, r2, r3]

    it "rejects every protected endpoint with 401 UNAUTHORIZED when session cookie is missing or empty" $ \(pool, rlEnv, emailEnv, eqEnv, fxEnv) -> do
      let app' = appWithoutLogging cfg authCfg rlEnv emailEnv eqEnv fxEnv pool
          protectedPaths =
            [ "/api/auth/me",
              "/api/profile",
              "/api/assets",
              "/api/expenses",
              "/api/preferences",
              "/api/valuations",
              "/api/fx/rates",
              "/api/net-worth",
              "/api/investor-profile",
              "/api/stores",
              "/api/products",
              "/api/shopping-lists",
              "/api/nudges",
              "/api/nudges/history",
              "/api/equities/analyze/AAPL",
              "/api/equities/analyze/batch/default"
            ]
          expectedBody =
            Just
              ( object
                  [ "errorCode" .= ("UNAUTHORIZED" :: String),
                    "errorMessage" .= ("Sign in to continue." :: String),
                    "errorDetails" .= Null
                  ] ::
                  Value
              )
      mapM_
        ( \p -> do
            rMissing <- getReq app' p []
            simpleStatus rMissing `shouldBe` status401
            decode (simpleBody rMissing) `shouldBe` expectedBody

            rEmpty <- getReq app' p [(hCookie, "wanaka_session=")]
            simpleStatus rEmpty `shouldBe` status401
            decode (simpleBody rEmpty) `shouldBe` expectedBody
        )
        protectedPaths

  describe "static SPA serving (when STATIC_DIR is configured)" $ do
    let withStaticDir :: (FilePath -> IO a) -> IO a
        withStaticDir = bracket create removePathForcibly
          where
            create = do
              tmp <- getTemporaryDirectory
              let dir = tmp </> "wpf-static-spa-test"
              removePathForcibly dir
              createDirectoryIfMissing True (dir </> "assets")
              writeFile (dir </> "index.html") "<!doctype html><html><body>SPA</body></html>"
              writeFile (dir </> "favicon.svg") "<svg/>"
              writeFile (dir </> "assets" </> "index-abc.js") "console.log('ok')"
              pure dir

    it "serves static assets, falls back to index.html for SPA routes, and keeps /api routed to Servant" $ \(pool, rlEnv, emailEnv, eqEnv, fxEnv) ->
      withStaticDir $ \dir -> do
        let app' = appWithStaticWithoutLogging (Just dir) cfg authCfg rlEnv emailEnv eqEnv fxEnv pool

        rRoot <- getReq app' "/" []
        simpleStatus rRoot `shouldBe` status200
        lookup hContentType (simpleHeaders rRoot) `shouldBe` Just "text/html; charset=utf-8"
        lookup hCacheControl (simpleHeaders rRoot) `shouldBe` Just "no-cache"
        simpleBody rRoot `shouldBe` "<!doctype html><html><body>SPA</body></html>"

        rJs <- getReq app' "/assets/index-abc.js" []
        simpleStatus rJs `shouldBe` status200
        lookup hContentType (simpleHeaders rJs) `shouldBe` Just "text/javascript; charset=utf-8"
        lookup hCacheControl (simpleHeaders rJs) `shouldBe` Just "public, max-age=31536000, immutable"
        simpleBody rJs `shouldBe` "console.log('ok')"

        rFavicon <- getReq app' "/favicon.svg" []
        simpleStatus rFavicon `shouldBe` status200
        lookup hContentType (simpleHeaders rFavicon) `shouldBe` Just "image/svg+xml"
        lookup hCacheControl (simpleHeaders rFavicon) `shouldBe` Just "no-cache"

        -- SPA routes including /assets and /assets/:id fall back to index.html
        mapM_
          ( \p -> do
              r <- getReq app' p []
              simpleStatus r `shouldBe` status200
              lookup hContentType (simpleHeaders r) `shouldBe` Just "text/html; charset=utf-8"
              simpleBody r `shouldBe` "<!doctype html><html><body>SPA</body></html>"
          )
          ["/expenses", "/assets", "/assets/550e8400-e29b-41d4-a716-446655440000", "/investor-profile"]

        -- Missing asset files return 404 rather than HTML
        rMissingAsset <- getReq app' "/assets/missing.js" []
        simpleStatus rMissingAsset `shouldBe` status404

        -- Path traversal is rejected
        rTraversal <- getReq app' "/../etc/passwd" []
        simpleStatus rTraversal `shouldBe` status404

        -- /api endpoints continue to hit Servant and JSON errors
        rHealth <- getReq app' "/api/health" []
        simpleStatus rHealth `shouldBe` status200
        decode (simpleBody rHealth) `shouldBe` Just (object ["status" .= ("ok" :: String)] :: Value)

        rApi404 <- getReq app' "/api/no-such-route" []
        simpleStatus rApi404 `shouldBe` status404
        lookup hContentType (simpleHeaders rApi404) `shouldBe` Just "application/json;charset=utf-8"

  describe "security headers and CSRF middleware on Server WAI app" $ do
    it "emits security headers on API responses and toggles HSTS via secureCookie" $ \(pool, rlEnv, emailEnv, eqEnv, fxEnv) -> do
      rHttp <- getReq (appWithoutLogging cfg authCfg rlEnv emailEnv eqEnv fxEnv pool) "/api/health" []
      lookup "X-Content-Type-Options" (simpleHeaders rHttp) `shouldBe` Just "nosniff"
      lookup "X-Frame-Options" (simpleHeaders rHttp) `shouldBe` Just "DENY"
      lookup "Content-Security-Policy" (simpleHeaders rHttp) `shouldSatisfy` isJust
      lookup "Strict-Transport-Security" (simpleHeaders rHttp) `shouldBe` Nothing

      rHttps <- getReq (appWithoutLogging secureCfg authCfg rlEnv emailEnv eqEnv fxEnv pool) "/api/health" []
      lookup "Strict-Transport-Security" (simpleHeaders rHttps)
        `shouldBe` Just "max-age=31536000; includeSubDomains"

    it "rejects cross-origin mutating requests with 403 CSRF_ORIGIN_MISMATCH" $ \(pool, rlEnv, emailEnv, eqEnv, fxEnv) -> do
      let app' = appWithoutLogging secureCfg authCfg rlEnv emailEnv eqEnv fxEnv pool
      res <-
        send
          app'
          methodPost
          "/api/auth/logout"
          [(hHost, "finance.wanaka.com.ar"), ("Origin", "https://attacker.example")]
          ""
      simpleStatus res `shouldBe` status403
      decode (simpleBody res)
        `shouldBe` Just
          ( object
              [ "errorCode" .= ("CSRF_ORIGIN_MISMATCH" :: String),
                "errorMessage" .= ("Cross-site request rejected." :: String),
                "errorDetails" .= Null
              ] ::
              Value
          )

    it "enforces login IP rate limiting with 429 RATE_LIMITED and Retry-After on the full Server WAI app" $ \(pool, _, emailEnv, eqEnv, fxEnv) -> do
      tightRl <- newRateLimitEnv defaultRateLimitConfig {loginIpMax = 2, authWindowSeconds = 60}
      let app' = appWithoutLogging cfg authCfg tightRl emailEnv eqEnv fxEnv pool
          hdrs = [(hContentType, "application/json"), ("X-Forwarded-For", "198.51.100.77")]
          badBody = "{\"username\":\"\",\"password\":\"\"}"
      r1 <- send app' methodPost "/api/auth/login" hdrs badBody
      r2 <- send app' methodPost "/api/auth/login" hdrs badBody
      r3 <- send app' methodPost "/api/auth/login" hdrs badBody
      simpleStatus r1 `shouldBe` status401
      simpleStatus r2 `shouldBe` status401
      simpleStatus r3 `shouldBe` status429
      lookup "Retry-After" (simpleHeaders r3) `shouldSatisfy` isJust
      case decode (simpleBody r3) of
        Just (Object o) -> KM.lookup "errorCode" o `shouldBe` Just (String "RATE_LIMITED")
        _ -> expectationFailure "expected JSON ApiError body"
