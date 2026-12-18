-- | HTTP security response headers and CSRF Origin / Referer / Sec-Fetch-Site
-- verification middleware.
--
-- Defense-in-depth alongside @HttpOnly; SameSite=Lax@ session cookies:
--
--   * Every response receives @X-Content-Type-Options@, @X-Frame-Options@,
--     @Referrer-Policy@, @Permissions-Policy@, @Content-Security-Policy@, and
--     (when HTTPS / @SESSION_SECURE_COOKIE=true@) @Strict-Transport-Security@.
--   * Mutating requests (@POST@, @PUT@, @PATCH@, @DELETE@) carrying browser
--     origin metadata (@Origin@, @Referer@, or @Sec-Fetch-Site@) must match
--     the request's own origin or an explicitly allowed origin; cross-site
--     requests fail with @403 CSRF_ORIGIN_MISMATCH@ before touching handlers.
--   * Native mobile clients (iOS/macOS URLSession, Android OkHttp) and CLI
--     tools (@curl@) do not send @Origin@ / @Referer@ headers and pass through.
module SecurityMiddleware
  ( Origin (..),
    SecurityConfig (..),
    defaultContentSecurityPolicy,
    defaultSecurityConfig,
    parseOrigin,
    parseOriginList,
    requestEffectiveOrigin,
    isMutatingMethod,
    isCsrfAllowed,
    securityHeadersMiddleware,
    csrfOriginMiddleware,
  )
where

import Data.ByteString (ByteString)
import Data.Char (isSpace)
import Data.List (nub)
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import qualified Data.Text as T
import Data.Text.Encoding (decodeUtf8With)
import Data.Text.Encoding.Error (lenientDecode)
import Network.HTTP.Types
  ( Header,
    HeaderName,
    Method,
    hHost,
    hReferer,
    methodDelete,
    methodPatch,
    methodPost,
    methodPut,
    status403,
  )
import Network.Wai
  ( Middleware,
    Request,
    mapResponseHeaders,
    requestHeaderHost,
    requestHeaders,
    requestMethod,
  )
import Text.Read (readMaybe)

import ApiError (jsonErrorResponse)

data Origin = Origin
  { originScheme :: Text, -- ^ lowercase: "http" or "https"
    originHost :: Text,   -- ^ lowercase hostname (bracketed IPv6 preserved)
    originPort :: Int     -- ^ normalized (80 for http, 443 for https)
  }
  deriving stock (Eq, Ord, Show)

data SecurityConfig = SecurityConfig
  { enableHsts :: Bool,
    allowedOrigins :: [Origin],
    contentSecurityPolicy :: ByteString
  }
  deriving stock (Eq, Show)

-- | CSP tuned for the Wanaka React SPA: external scripts blocked, Tailwind/Recharts
-- inline styles and Google Fonts (Inter) permitted, framing disallowed.
defaultContentSecurityPolicy :: ByteString
defaultContentSecurityPolicy =
  "default-src 'self'; "
    <> "script-src 'self'; "
    <> "style-src 'self' 'unsafe-inline' https://fonts.googleapis.com; "
    <> "font-src 'self' https://fonts.gstatic.com data:; "
    <> "img-src 'self' data: blob:; "
    <> "connect-src 'self'; "
    <> "frame-ancestors 'none'; "
    <> "base-uri 'self'; "
    <> "form-action 'self'; "
    <> "object-src 'none'"

-- | Build a 'SecurityConfig'. In local HTTP development (@enableHsts = False@),
-- loopback Vite dev origins (@http://localhost:5173@, @http://127.0.0.1:5173@)
-- are included automatically so the Vite proxy works without extra config.
defaultSecurityConfig :: Bool -> [Text] -> SecurityConfig
defaultSecurityConfig hsts extraRaw =
  let devOrigins =
        if hsts
          then []
          else mapMaybe parseOrigin ["http://localhost:5173", "http://127.0.0.1:5173"]
      configured = mapMaybe parseOrigin extraRaw
   in SecurityConfig
        { enableHsts = hsts,
          allowedOrigins = nub (configured ++ devOrigins),
          contentSecurityPolicy = defaultContentSecurityPolicy
        }

-- | Parse comma-separated origin URLs (e.g. from @SECURITY_ALLOWED_ORIGINS@).
parseOriginList :: Text -> [Text]
parseOriginList = filter (not . T.null) . map T.strip . T.splitOn ","

-- | Parse an HTTP(S) origin from either an @Origin@ header value or a full
-- @Referer@ URL (stripping path/query/fragment). Rejects @"null"@, embedded
-- credentials, non-HTTP(S) schemes, and out-of-range ports.
parseOrigin :: Text -> Maybe Origin
parseOrigin raw = do
  let trimmed = T.strip raw
  if T.null trimmed || T.toLower trimmed == "null"
    then Nothing
    else do
      let (rawScheme, afterScheme) = T.breakOn "://" trimmed
      rest <- T.stripPrefix "://" afterScheme
      scheme <- normalizeScheme (T.toLower rawScheme)
      let authority = T.takeWhile (\c -> c /= '/' && c /= '?' && c /= '#') rest
      if T.null authority || T.any (\c -> c == '@' || isSpace c) authority
        then Nothing
        else do
          (host, mPort) <- parseHostPort authority
          let port = maybe (defaultPort scheme) id mPort
          pure Origin {originScheme = scheme, originHost = T.toLower host, originPort = port}
  where
    normalizeScheme "http" = Just "http"
    normalizeScheme "https" = Just "https"
    normalizeScheme _ = Nothing

    defaultPort "https" = 443
    defaultPort _ = 80

    parseHostPort :: Text -> Maybe (Text, Maybe Int)
    parseHostPort auth
      | "[" `T.isPrefixOf` auth =
          let (inside, afterClose) = T.breakOn "]" (T.drop 1 auth)
           in case T.stripPrefix "]" afterClose of
                Nothing -> Nothing
                Just tailPart
                  | T.null inside -> Nothing
                  | T.null tailPart -> Just ("[" <> inside <> "]", Nothing)
                  | Just portTxt <- T.stripPrefix ":" tailPart ->
                      (\p -> ("[" <> inside <> "]", Just p)) <$> parsePort portTxt
                  | otherwise -> Nothing
      | otherwise =
          case T.breakOn ":" auth of
            (h, "")
              | T.null h -> Nothing
              | otherwise -> Just (h, Nothing)
            (h, portPart) -> do
              portTxt <- T.stripPrefix ":" portPart
              if T.null h || ":" `T.isInfixOf` portTxt
                then Nothing
                else (\p -> (h, Just p)) <$> parsePort portTxt

    parsePort :: Text -> Maybe Int
    parsePort t = case readMaybe (T.unpack t) of
      Just p | p >= 1 && p <= 65535 -> Just p
      _ -> Nothing

-- | Effective origin of the incoming request, honoring @X-Forwarded-Proto@ and
-- @X-Forwarded-Host@ when running behind Cloud Run / reverse proxies.
requestEffectiveOrigin :: Bool -> Request -> Maybe Origin
requestEffectiveOrigin defaultHttps req = do
  hostRaw <-
    firstHeaderVal hXForwardedHost req
      `orElse` (decodeHeader <$> requestHeaderHost req)
      `orElse` firstHeaderVal hHost req
  let scheme =
        case T.toLower <$> firstHeaderVal hXForwardedProto req of
          Just "https" -> "https"
          Just "http" -> "http"
          _ -> if defaultHttps then "https" else "http"
  parseOrigin (scheme <> "://" <> hostRaw)
  where
    orElse :: Maybe a -> Maybe a -> Maybe a
    orElse (Just x) _ = Just x
    orElse Nothing y = y

isMutatingMethod :: Method -> Bool
isMutatingMethod m = m `elem` [methodPost, methodPut, methodPatch, methodDelete]

-- | Evaluate whether a request passes CSRF @Origin@ / @Referer@ / @Sec-Fetch-Site@ checks.
isCsrfAllowed :: SecurityConfig -> Request -> Bool
isCsrfAllowed cfg req
  | not (isMutatingMethod (requestMethod req)) = True
  | Just rawOrigin <- lookupHeader hOriginHeader req =
      case parseOrigin rawOrigin of
        Just origin -> originMatches origin
        Nothing -> False
  | Just rawReferer <- lookupHeader hReferer req =
      case parseOrigin rawReferer of
        Just origin -> originMatches origin
        Nothing -> False
  | Just fetchSite <- T.toLower . T.strip <$> lookupHeader hSecFetchSite req =
      fetchSite /= "cross-site"
  | otherwise = True
  where
    effective = requestEffectiveOrigin cfg.enableHsts req
    originMatches o = (Just o == effective) || (o `elem` cfg.allowedOrigins)

-- | Attach standard HTTP security headers to every response without clobbering
-- headers already explicitly set by downstream handlers.
securityHeadersMiddleware :: SecurityConfig -> Middleware
securityHeadersMiddleware cfg innerApp req respond =
  innerApp req (respond . mapResponseHeaders addHeaders)
  where
    addHeaders :: [Header] -> [Header]
    addHeaders existing =
      existing ++ [h | h@(name, _) <- requiredHeaders, Nothing == lookup name existing]

    requiredHeaders :: [Header]
    requiredHeaders =
      [ ("X-Content-Type-Options", "nosniff"),
        ("X-Frame-Options", "DENY"),
        ("Referrer-Policy", "strict-origin-when-cross-origin"),
        ("Permissions-Policy", "geolocation=(self), camera=(), microphone=()"),
        ("Content-Security-Policy", cfg.contentSecurityPolicy)
      ]
        ++ [ ("Strict-Transport-Security", "max-age=31536000; includeSubDomains")
           | cfg.enableHsts
           ]

-- | Reject cross-site mutating browser requests with @403 CSRF_ORIGIN_MISMATCH@.
csrfOriginMiddleware :: SecurityConfig -> Middleware
csrfOriginMiddleware cfg innerApp req respond
  | isCsrfAllowed cfg req = innerApp req respond
  | otherwise =
      respond $
        jsonErrorResponse
          status403
          "CSRF_ORIGIN_MISMATCH"
          "Cross-site request rejected."

-- ----------------------------------------------------------------- Helpers

hOriginHeader :: HeaderName
hOriginHeader = "Origin"

hSecFetchSite :: HeaderName
hSecFetchSite = "Sec-Fetch-Site"

hXForwardedHost :: HeaderName
hXForwardedHost = "X-Forwarded-Host"

hXForwardedProto :: HeaderName
hXForwardedProto = "X-Forwarded-Proto"

lookupHeader :: HeaderName -> Request -> Maybe Text
lookupHeader name req = decodeHeader <$> lookup name (requestHeaders req)

firstHeaderVal :: HeaderName -> Request -> Maybe Text
firstHeaderVal name req = do
  raw <- lookupHeader name req
  let firstVal = T.strip (T.takeWhile (/= ',') raw)
  if T.null firstVal then Nothing else Just firstVal

decodeHeader :: ByteString -> Text
decodeHeader = decodeUtf8With lenientDecode
