module Main where

import Control.Concurrent.Async (withAsync)
import Control.Exception (bracket_)
import Crypto.Random (getRandomBytes)
import qualified Data.ByteString as BS
import qualified Data.ByteString.Lazy.Char8 as BL
import Data.Char (toLower)
import qualified Data.Configurator as C
import qualified Data.Configurator.Types as C
import Data.Int (Int32)
import qualified Data.Map.Strict as Map
import Data.Maybe (fromMaybe)
import Data.Text (Text, pack)
import qualified Data.Text as T
import qualified Data.Text.IO as TIO
import Data.Time (Day, UTCTime, addUTCTime, getCurrentTime)
import Data.Time.Format.ISO8601 (iso8601ParseM)
import qualified Data.UUID as UUID
import Data.UUID.V4 (nextRandom)
import qualified Hasql.Connection.Setting as Setting
import qualified Hasql.Connection.Setting.Connection as ConnSetting
import qualified Hasql.Pool as P
import qualified Hasql.Pool.Config as PoolConfig
import Network.HTTP.Client.TLS (newTlsManager)
import Network.Wai.Handler.Warp (run)
import Rel8 (Result)
import System.Environment (getArgs, lookupEnv)
import System.Exit (die)
import System.IO (hFlush, hGetEcho, hIsTerminalDevice, hPutStrLn, hSetEcho, stderr, stdin, stdout)
import Text.Read (readMaybe)

import AccountRepo (insertInviteCode, listInviteCodes, revokeInviteCode)
import ApiDocs (apiSpecJson)
import AuthController (AuthConfig (..), defaultAuthConfig)
import AuthDTO (parseRegistrationMode)
import DbError (DbFailure (..), classifyDbError)
import EmailService (EmailConfig (..), EmailProvider (..), defaultEmailConfig, newEmailEnv, parseEmailProvider, sendInviteEmail)
import EquityService (EquityConfig (..), defaultEquityConfig, newEquityEnv)
import FxClient (parseFxProvider)
import FxService (FxConfig (..), backfillDateRange, defaultFxConfig, newFxEnv, syncTodaySnapshot)
import Fx (FxSnapshot (..))
import MarketDataProvider (parseProviderOrder)
import Migration
  ( AppliedMigration (..),
    MigrationFile (..),
    MigrationRunResult (..),
    MigrationStatus (..),
    getMigrationStatus,
    runMigrationsUp,
  )
import Password (hashPassword)
import RateLimiter (RateLimitConfig (..), defaultRateLimitConfig, newRateLimitEnv)
import SecurityMiddleware (SecurityConfig, defaultSecurityConfig, parseOriginList)
import Server (appWithSecurity)
import Session (SessionConfig (..), sessionCleanupLoop)
import Tables (InviteCode (..), User (..))
import UserRepo (insertUser, setPasswordHash)

data DbConfig = DbConfig
  { dbName :: String
  , dbUser :: String
  , dbPassword :: String
  , dbHost :: String
  , dbPort :: Int
  , dbSslMode :: Maybe String
  }

lookupNonEmptyEnv :: String -> IO (Maybe String)
lookupNonEmptyEnv key = do
  val <- lookupEnv key
  pure $ case val of
    Just s | not (null s) -> Just s
    _ -> Nothing

parseBool :: String -> Maybe Bool
parseBool s = case map toLower s of
  "true" -> Just True
  "1" -> Just True
  "yes" -> Just True
  "false" -> Just False
  "0" -> Just False
  "no" -> Just False
  _ -> Nothing

formatLibpqConnString :: DbConfig -> Text
formatLibpqConnString conf =
  pack . unwords $
    [ kv "host" (dbHost conf)
    , kv "port" (show (dbPort conf))
    , kv "user" (dbUser conf)
    , kv "password" (dbPassword conf)
    , kv "dbname" (dbName conf)
    ]
      ++ maybe [] (\m -> [kv "sslmode" m]) (dbSslMode conf)
 where
  -- libpq keyword/value string; values are quoted so an empty password parses
  kv k v = k ++ "='" ++ concatMap esc v ++ "'"
  esc c = if c == '\\' || c == '\'' then ['\\', c] else [c]

makeDbConfigFromConf :: C.Config -> IO (Maybe DbConfig)
makeDbConfigFromConf conf = do
  dbConfName <- C.lookup conf "database.name" :: IO (Maybe String)
  dbConfUser <- C.lookup conf "database.user" :: IO (Maybe String)
  dbConfPassword <- C.lookup conf "database.password" :: IO (Maybe String)
  dbConfHost <- C.lookup conf "database.host" :: IO (Maybe String)
  dbConfPort <- C.lookup conf "database.port" :: IO (Maybe Int)
  confSsl <- C.lookup conf "database.sslmode" :: IO (Maybe String)
  envSsl <- lookupNonEmptyEnv "DB_SSLMODE"
  let ssl = case envSsl of
        Just s -> Just s
        Nothing -> confSsl
  return $
    DbConfig
      <$> dbConfName
      <*> dbConfUser
      <*> dbConfPassword
      <*> dbConfHost
      <*> dbConfPort
      <*> Just ssl

makeDbConfigFromEnv :: IO (Maybe DbConfig)
makeDbConfigFromEnv =
  lookupNonEmptyEnv "DB_HOST" >>= \case
    Nothing -> pure Nothing
    Just host -> do
      name <- fromMaybe "postgres" <$> lookupNonEmptyEnv "DB_NAME"
      user <- fromMaybe "postgres" <$> lookupNonEmptyEnv "DB_USER"
      password <- fromMaybe "" <$> lookupEnv "DB_PASSWORD"
      port <- fromMaybe 5432 . (>>= readMaybe) <$> lookupNonEmptyEnv "DB_PORT"
      ssl <- fromMaybe "require" <$> lookupNonEmptyEnv "DB_SSLMODE"
      pure . Just $
        DbConfig
          { dbName = name
          , dbUser = user
          , dbPassword = password
          , dbHost = host
          , dbPort = port
          , dbSslMode = Just ssl
          }

resolveConnString :: C.Config -> IO (Maybe Text)
resolveConnString conf =
  lookupNonEmptyEnv "DATABASE_URL" >>= \case
    Just url -> pure (Just (pack url))
    Nothing ->
      makeDbConfigFromEnv >>= \case
        Just envDb -> pure (Just (formatLibpqConnString envDb))
        Nothing -> fmap formatLibpqConnString <$> makeDbConfigFromConf conf

makeSessionConfig :: C.Config -> IO SessionConfig
makeSessionConfig conf = do
  confMinutes <- C.lookupDefault (60 :: Int) conf "session.ttl_minutes"
  confDays <- C.lookupDefault (30 :: Int) conf "session.remember_days"
  confSecure <- C.lookupDefault False conf "session.secure_cookie"
  confSliding <- C.lookupDefault True conf "session.sliding_expiry"
  confCleanupSecs <- C.lookupDefault (3600 :: Int) conf "session.cleanup_interval_seconds"
  minutes <- fromMaybe confMinutes . (>>= readMaybe) <$> lookupNonEmptyEnv "SESSION_TTL_MINUTES"
  days <- fromMaybe confDays . (>>= readMaybe) <$> lookupNonEmptyEnv "SESSION_REMEMBER_DAYS"
  secure <- fromMaybe confSecure . (>>= parseBool) <$> lookupNonEmptyEnv "SESSION_SECURE_COOKIE"
  sliding <- fromMaybe confSliding . (>>= parseBool) <$> lookupNonEmptyEnv "SESSION_SLIDING_EXPIRY"
  cleanupSecs <- fromMaybe confCleanupSecs . (>>= readMaybe) <$> lookupNonEmptyEnv "SESSION_CLEANUP_INTERVAL_SECONDS"
  pure
    SessionConfig
      { ttl = fromIntegral (minutes * 60)
      , rememberTtl = fromIntegral (days * 24 * 60 * 60)
      , secureCookie = secure
      , slidingExpiry = sliding
      , cleanupIntervalSeconds = max 0 cleanupSecs
      }

makeSecurityConfig :: C.Config -> Bool -> Text -> IO SecurityConfig
makeSecurityConfig conf enableHsts appBaseUrl = do
  confAllowed <- C.lookupDefault ("" :: Text) conf "security.allowed_origins"
  rawAllowed <- maybe confAllowed pack <$> lookupNonEmptyEnv "SECURITY_ALLOWED_ORIGINS"
  pure (defaultSecurityConfig enableHsts (appBaseUrl : parseOriginList rawAllowed))

makeEquityConfig :: C.Config -> IO EquityConfig
makeEquityConfig conf = do
  let d = defaultEquityConfig
  confPeriod <- C.lookupDefault d.fetchPeriod conf "equity.period"
  confInterval <- C.lookupDefault d.fetchInterval conf "equity.interval"
  confTtl <- C.lookupDefault d.cacheTtlSeconds conf "equity.cache_ttl_seconds"
  confStaleTtl <- C.lookupDefault d.staleCacheTtlSeconds conf "equity.stale_cache_ttl_seconds"
  confMaxEntries <- C.lookupDefault d.maxCacheEntries conf "equity.max_cache_entries"
  confConc <- C.lookupDefault d.maxConcurrency conf "equity.max_concurrency"
  confAiEnabled <- C.lookupDefault d.aiEnabled conf "equity.ai_enabled"
  confAiModel <- C.lookupDefault d.aiModel conf "equity.ai_model"
  confAiKeyEnv <- C.lookupDefault d.aiApiKeyEnv conf "equity.ai_api_key_env"
  confQuotaHourly <- C.lookupDefault d.aiQuotaHourly conf "equity.ai_quota_hourly"
  confQuotaDaily <- C.lookupDefault d.aiQuotaDaily conf "equity.ai_quota_daily"
  confMdProvider <- C.lookupDefault ("auto" :: Text) conf "equity.market_data_provider"
  confTdKeyEnv <- C.lookupDefault d.twelveDataApiKeyEnv conf "equity.twelvedata_api_key_env"
  confEodhdKeyEnv <- C.lookupDefault d.eodhdApiKeyEnv conf "equity.eodhd_api_key_env"
  confCooldown <- C.lookupDefault d.provider429CooldownSeconds conf "equity.provider_429_cooldown_seconds"

  period <- maybe confPeriod pack <$> lookupNonEmptyEnv "EQUITY_FETCH_PERIOD"
  interval <- maybe confInterval pack <$> lookupNonEmptyEnv "EQUITY_FETCH_INTERVAL"
  ttlSecs <- fromMaybe confTtl . (>>= readMaybe) <$> lookupNonEmptyEnv "EQUITY_CACHE_TTL_SECONDS"
  staleTtlSecs <- fromMaybe confStaleTtl . (>>= readMaybe) <$> lookupNonEmptyEnv "EQUITY_STALE_CACHE_TTL_SECONDS"
  maxEntries <- fromMaybe confMaxEntries . (>>= readMaybe) <$> lookupNonEmptyEnv "EQUITY_MAX_CACHE_ENTRIES"
  conc <- fromMaybe confConc . (>>= readMaybe) <$> lookupNonEmptyEnv "EQUITY_MAX_CONCURRENCY"
  aiEnabledVal <- fromMaybe confAiEnabled . (>>= parseBool) <$> lookupNonEmptyEnv "EQUITY_AI_ENABLED"
  aiModelVal <- maybe confAiModel pack <$> lookupNonEmptyEnv "EQUITY_AI_MODEL"
  aiKeyEnvVal <- maybe confAiKeyEnv pack <$> lookupNonEmptyEnv "EQUITY_AI_API_KEY_ENV"
  quotaHourly <- fromMaybe confQuotaHourly . (>>= readMaybe) <$> lookupNonEmptyEnv "EQUITY_AI_QUOTA_HOURLY"
  quotaDaily <- fromMaybe confQuotaDaily . (>>= readMaybe) <$> lookupNonEmptyEnv "EQUITY_AI_QUOTA_DAILY"
  mdProviderStr <- maybe confMdProvider pack <$> lookupNonEmptyEnv "EQUITY_MARKET_DATA_PROVIDER"
  tdKeyEnvVal <- maybe confTdKeyEnv pack <$> lookupNonEmptyEnv "EQUITY_TWELVEDATA_API_KEY_ENV"
  eodhdKeyEnvVal <- maybe confEodhdKeyEnv pack <$> lookupNonEmptyEnv "EQUITY_EODHD_API_KEY_ENV"
  cooldownSecs <- fromMaybe confCooldown . (>>= readMaybe) <$> lookupNonEmptyEnv "EQUITY_PROVIDER_429_COOLDOWN_SECONDS"
  pure
    d
      { fetchPeriod = period
      , fetchInterval = interval
      , cacheTtlSeconds = max 0 ttlSecs
      , staleCacheTtlSeconds = max 0 staleTtlSecs
      , maxCacheEntries = max 1 maxEntries
      , maxConcurrency = max 1 conc
      , aiEnabled = aiEnabledVal
      , aiModel = aiModelVal
      , aiApiKeyEnv = aiKeyEnvVal
      , aiQuotaHourly = max 0 quotaHourly
      , aiQuotaDaily = max 0 quotaDaily
      , marketDataProviders = parseProviderOrder mdProviderStr
      , twelveDataApiKeyEnv = tdKeyEnvVal
      , eodhdApiKeyEnv = eodhdKeyEnvVal
      , provider429CooldownSeconds = max 0 cooldownSecs
      }

makeRateLimitConfig :: C.Config -> IO RateLimitConfig
makeRateLimitConfig conf = do
  let d = defaultRateLimitConfig
  confEnabled <- C.lookupDefault d.rateLimitEnabled conf "rate_limit.enabled"
  confWin <- C.lookupDefault d.authWindowSeconds conf "rate_limit.auth_window_seconds"
  confLoginIp <- C.lookupDefault d.loginIpMax conf "rate_limit.login_ip_max"
  confLoginAcct <- C.lookupDefault d.loginAccountMax conf "rate_limit.login_account_max"
  confRegIp <- C.lookupDefault d.registerIpMax conf "rate_limit.register_ip_max"
  confPwResetIp <- C.lookupDefault d.passwordResetIpMax conf "rate_limit.password_reset_ip_max"
  confVerifyIp <- C.lookupDefault d.verifyEmailIpMax conf "rate_limit.verify_email_ip_max"

  enabledVal <- fromMaybe confEnabled . (>>= parseBool) <$> lookupNonEmptyEnv "RATE_LIMIT_ENABLED"
  winVal <- fromMaybe confWin . (>>= readMaybe) <$> lookupNonEmptyEnv "RATE_LIMIT_AUTH_WINDOW_SECONDS"
  loginIpVal <- fromMaybe confLoginIp . (>>= readMaybe) <$> lookupNonEmptyEnv "RATE_LIMIT_LOGIN_IP_MAX"
  loginAcctVal <- fromMaybe confLoginAcct . (>>= readMaybe) <$> lookupNonEmptyEnv "RATE_LIMIT_LOGIN_ACCOUNT_MAX"
  regIpVal <- fromMaybe confRegIp . (>>= readMaybe) <$> lookupNonEmptyEnv "RATE_LIMIT_REGISTER_IP_MAX"
  pwResetIpVal <- fromMaybe confPwResetIp . (>>= readMaybe) <$> lookupNonEmptyEnv "RATE_LIMIT_PASSWORD_RESET_IP_MAX"
  verifyIpVal <- fromMaybe confVerifyIp . (>>= readMaybe) <$> lookupNonEmptyEnv "RATE_LIMIT_VERIFY_EMAIL_IP_MAX"
  pure
    RateLimitConfig
      { rateLimitEnabled = enabledVal
      , authWindowSeconds = max 1 winVal
      , loginIpMax = max 0 loginIpVal
      , loginAccountMax = max 0 loginAcctVal
      , registerIpMax = max 0 regIpVal
      , passwordResetIpMax = max 0 pwResetIpVal
      , verifyEmailIpMax = max 0 verifyIpVal
      }

makeFxConfig :: C.Config -> IO FxConfig
makeFxConfig conf = do
  let d = defaultFxConfig
  confProvider <- C.lookupDefault ("auto" :: Text) conf "fx.provider"
  confUrl <- C.lookup conf "fx.provider_url" :: IO (Maybe Text)
  confTtl <- C.lookupDefault d.cacheTtlSeconds conf "fx.cache_ttl_seconds"
  confBackoff <- C.lookupDefault d.retryBackoffSeconds conf "fx.retry_backoff_seconds"
  confTimeout <- C.lookupDefault d.timeoutSeconds conf "fx.timeout_seconds"
  confBackfill <- C.lookupDefault d.historicalBackfill conf "fx.historical_backfill"
  confMaxBackfill <- C.lookupDefault d.maxBackfillPerRequest conf "fx.max_backfill_per_request"

  providerName <- maybe confProvider pack <$> lookupNonEmptyEnv "FX_PROVIDER"
  envUrl <- fmap pack <$> lookupNonEmptyEnv "FX_PROVIDER_URL"
  ttlSecs <- fromMaybe confTtl . (>>= readMaybe) <$> lookupNonEmptyEnv "FX_CACHE_TTL_SECONDS"
  backoffSecs <- fromMaybe confBackoff . (>>= readMaybe) <$> lookupNonEmptyEnv "FX_RETRY_BACKOFF_SECONDS"
  timeoutSecs <- fromMaybe confTimeout . (>>= readMaybe) <$> lookupNonEmptyEnv "FX_TIMEOUT_SECONDS"
  backfillEnabled <- fromMaybe confBackfill . (>>= parseBool) <$> lookupNonEmptyEnv "FX_HISTORICAL_BACKFILL"
  maxBackfill <- fromMaybe confMaxBackfill . (>>= readMaybe) <$> lookupNonEmptyEnv "FX_MAX_BACKFILL_PER_REQUEST"
  let resolvedUrl = case envUrl of
        Just u -> Just u
        Nothing -> confUrl
  pure
    d
      { fxProvider = parseFxProvider providerName resolvedUrl
      , cacheTtlSeconds = max 0 ttlSecs
      , retryBackoffSeconds = max 0 backoffSecs
      , timeoutSeconds = max 1 timeoutSecs
      , historicalBackfill = backfillEnabled
      , maxBackfillPerRequest = max 0 maxBackfill
      }

makeAuthConfig :: C.Config -> IO AuthConfig
makeAuthConfig conf = do
  let d = defaultAuthConfig
  confMode <- C.lookupDefault ("invite" :: Text) conf "auth.registration_mode"
  confVerify <- C.lookupDefault d.requireEmailVerification conf "auth.require_email_verification"
  modeStr <- maybe confMode pack <$> lookupNonEmptyEnv "AUTH_REGISTRATION_MODE"
  reqVerify <- fromMaybe confVerify . (>>= parseBool) <$> lookupNonEmptyEnv "AUTH_REQUIRE_EMAIL_VERIFICATION"
  pure
    d
      { registrationMode = parseRegistrationMode modeStr
      , requireEmailVerification = reqVerify
      }

makeEmailConfig :: C.Config -> IO EmailConfig
makeEmailConfig conf = do
  let d = defaultEmailConfig
  confProvider <- C.lookupDefault ("log" :: Text) conf "email.provider"
  confFrom <- C.lookupDefault d.fromAddress conf "email.from"
  confApiKeyEnv <- C.lookup conf "email.api_key_env" :: IO (Maybe Text)
  confBaseUrl <- C.lookupDefault d.appBaseUrl conf "email.app_base_url"
  confTimeout <- C.lookupDefault d.timeoutSeconds conf "email.timeout_seconds"

  providerStr <- maybe confProvider pack <$> lookupNonEmptyEnv "EMAIL_PROVIDER"
  let provider = parseEmailProvider providerStr
      defaultKeyEnv = case provider of
        EmailProviderPostmark -> "POSTMARK_SERVER_TOKEN"
        _ -> "RESEND_API_KEY"
  fromAddr <- maybe confFrom pack <$> lookupNonEmptyEnv "EMAIL_FROM"
  envKeyEnv <- fmap pack <$> lookupNonEmptyEnv "EMAIL_API_KEY_ENV"
  baseUrl <- maybe confBaseUrl pack <$> lookupNonEmptyEnv "APP_BASE_URL"
  timeoutSecs <- fromMaybe confTimeout . (>>= readMaybe) <$> lookupNonEmptyEnv "EMAIL_TIMEOUT_SECONDS"
  pure
    d
      { emailProvider = provider
      , fromAddress = fromAddr
      , apiKeyEnv = fromMaybe (fromMaybe defaultKeyEnv confApiKeyEnv) envKeyEnv
      , appBaseUrl = baseUrl
      , timeoutSeconds = max 1 timeoutSecs
      }

main :: IO ()
main =
  getArgs >>= \case
    ["--openapi"] -> BL.putStrLn apiSpecJson
    ["user", "add", name] -> withPool $ \pool -> addUser pool (pack name)
    ["user", "password", name] -> withPool $ \pool -> changePassword pool (pack name)
    ("invite" : "create" : rest) -> withPool $ \pool -> createInviteCmd pool rest
    ("invite" : "send" : email : rest) -> withPoolAndConf $ \conf pool -> sendInviteCmd conf pool (pack email) rest
    ["invite", "list"] -> withPool listInvitesCmd
    ["invite", "revoke", code] -> withPool $ \pool -> revokeInviteCmd pool (pack code)
    ["fx", "snapshot"] -> withPoolAndConf fxSnapshotCmd
    ("fx" : "backfill" : rest) -> withPoolAndConf $ \conf pool -> fxBackfillCmd conf pool rest
    ("migrate" : "up" : rest) -> withPoolAndConf $ \conf pool -> migrateUpCmd conf pool rest
    ("migrate" : "status" : rest) -> withPoolAndConf $ \conf pool -> migrateStatusCmd conf pool rest
    [] -> runServer
    _ ->
      die . unlines $
        [ "Usage:"
        , "  wanaka-personal-financial-backend                                          run the server"
        , "  wanaka-personal-financial-backend --openapi                                print the OpenAPI spec"
        , "  wanaka-personal-financial-backend migrate up [--dir PATH]                  apply pending SQL migrations"
        , "  wanaka-personal-financial-backend migrate status [--dir PATH]              show applied/pending migrations"
        , "  wanaka-personal-financial-backend user add <username>                      create a user (asks for the password)"
        , "  wanaka-personal-financial-backend user password <username>                 change a user's password"
        , "  wanaka-personal-financial-backend invite create [--uses N] [--days D] [--note TEXT] [--code CODE]"
        , "  wanaka-personal-financial-backend invite send <email> [--uses N] [--days D] [--note TEXT] [--code CODE]"
        , "  wanaka-personal-financial-backend invite list                              list beta invite codes"
        , "  wanaka-personal-financial-backend invite revoke <code>                     revoke an invite code"
        , "  wanaka-personal-financial-backend fx snapshot                              fetch and persist today's FX rates"
        , "  wanaka-personal-financial-backend fx backfill --from YYYY-MM-DD --to YYYY-MM-DD"
        ]

-- | Optional so containerized deployments can configure everything via env vars.
loadConfig :: IO C.Config
loadConfig = C.load [C.Optional "application.conf"]

{- | A hasql pool configured from DATABASE_URL, DB_* env vars, or application.conf.
Connections are opened lazily on first use, so the server starts without Postgres.
-}
acquirePool :: C.Config -> IO P.Pool
acquirePool loadedConf =
  resolveConnString loadedConf >>= \case
    Nothing ->
      die
        "Error loading configuration: set DATABASE_URL, DB_HOST/DB_USER/DB_PASSWORD/DB_NAME, or provide application.conf with database { name user password host port }"
    Just connString -> do
      confPoolSize <- C.lookupDefault (10 :: Int) loadedConf "database.pool_size"
      envPoolSize <- (>>= readMaybe) <$> lookupNonEmptyEnv "DB_POOL_SIZE"
      let poolSize = max 1 (fromMaybe confPoolSize envPoolSize)
          connSettings = Setting.connection (ConnSetting.string connString)
      P.acquire $
        PoolConfig.settings
          [ PoolConfig.size poolSize
          , PoolConfig.acquisitionTimeout 60
          , PoolConfig.agingTimeout 60
          , PoolConfig.idlenessTimeout 60
          , PoolConfig.staticConnectionSettings [connSettings]
          ]

withPool :: (P.Pool -> IO ()) -> IO ()
withPool action = withPoolAndConf (\_ pool -> action pool)

withPoolAndConf :: (C.Config -> P.Pool -> IO ()) -> IO ()
withPoolAndConf action = do
  conf <- loadConfig
  pool <- acquirePool conf
  action conf pool
  P.release pool

runServer :: IO ()
runServer = do
  loadedConf <- loadConfig
  pool <- acquirePool loadedConf
  sessionConf <- makeSessionConfig loadedConf
  authConf <- makeAuthConfig loadedConf
  emailConf <- makeEmailConfig loadedConf
  secConf <- makeSecurityConfig loadedConf sessionConf.secureCookie emailConf.appBaseUrl
  rlConf <- makeRateLimitConfig loadedConf
  equityConf <- makeEquityConfig loadedConf
  fxConf <- makeFxConfig loadedConf
  tlsManager <- newTlsManager
  rlEnv <- newRateLimitEnv rlConf
  emailEnv <- newEmailEnv tlsManager emailConf
  equityEnv <- newEquityEnv tlsManager equityConf
  fxEnv <- newFxEnv pool tlsManager fxConf
  confPort <- C.lookupDefault (4000 :: Int) loadedConf "server.port"
  confStaticDir <- C.lookup loadedConf "server.static_dir" :: IO (Maybe FilePath)
  -- PORT and STATIC_DIR override application.conf (e.g. Cloud Run sets PORT=8080)
  port <- fromMaybe confPort . (>>= readMaybe) <$> lookupNonEmptyEnv "PORT"
  envStaticDir <- lookupNonEmptyEnv "STATIC_DIR"
  let staticDir = case envStaticDir of
        Just d -> Just d
        Nothing -> confStaticDir
  putStrLn $
    "Starting wanaka-personal-financial-backend on port "
      ++ show port
      ++ maybe "" (\d -> " (serving SPA from " ++ d ++ ")") staticDir
  withAsync (sessionCleanupLoop pool sessionConf.cleanupIntervalSeconds) $ \_ ->
    run port (appWithSecurity staticDir secConf sessionConf authConf rlEnv emailEnv equityEnv fxEnv pool)

-- ------------------------------------------------------------- user admin

addUser :: P.Pool -> Text -> IO ()
addUser pool name = do
  password <- readNewPassword
  hash <- hashPassword password
  uid <- UUID.toText <$> nextRandom
  now <- getCurrentTime
  insertUser User{userId = uid, username = T.strip name, passwordHash = hash, status = "enabled", emailVerifiedAt = Just now, createdAt = now} pool >>= \case
    Left e
      | classifyDbError e == UniqueViolation -> die ("A user named " ++ T.unpack name ++ " already exists (usernames ignore case).")
      | otherwise -> die ("Could not create the user: " ++ show (classifyDbError e) ++ " (is the database reachable and db/schema.sql applied?)")
    Right () -> putStrLn ("Created user " ++ T.unpack name ++ " with id " ++ T.unpack uid)

changePassword :: P.Pool -> Text -> IO ()
changePassword pool name = do
  password <- readNewPassword
  hash <- hashPassword password
  setPasswordHash name hash pool >>= \case
    Left e -> die ("Could not change the password: " ++ show (classifyDbError e) ++ " (is the database reachable?)")
    Right [] -> die ("No user named " ++ T.unpack name)
    Right _ -> putStrLn ("Password changed for " ++ T.unpack name)

-- | From the terminal (asked twice, not echoed), or the first line of stdin when piped.
readNewPassword :: IO Text
readNewPassword = do
  tty <- hIsTerminalDevice stdin
  password <-
    if tty
      then do
        first <- prompt "Password: "
        second <- prompt "Repeat password: "
        if first == second then pure first else die "The passwords don't match."
      else TIO.getLine
  if T.length password < 8 then die "The password must have at least 8 characters." else pure password
 where
  prompt label = do
    putStr label >> hFlush stdout
    echo <- hGetEcho stdin
    line <- bracket_ (hSetEcho stdin False) (hSetEcho stdin echo) TIO.getLine
    hPutStrLn stderr ""
    pure line

-- ---------------------------------------------------------- invite admin

data InviteOpts = InviteOpts
  { optUses :: Int32
  , optDays :: Maybe Int
  , optNote :: Maybe Text
  , optCode :: Maybe Text
  }

parseInviteOpts :: [String] -> Either String InviteOpts
parseInviteOpts = go (InviteOpts 1 Nothing Nothing Nothing)
 where
  go acc [] = Right acc
  go acc ("--uses" : n : rest) = case readMaybe n of
    Just k | k >= 1 -> go acc{optUses = fromIntegral (k :: Int)} rest
    _ -> Left "--uses must be a positive integer"
  go acc ("--days" : d : rest) = case readMaybe d of
    Just k | k >= 1 -> go acc{optDays = Just k} rest
    _ -> Left "--days must be a positive integer"
  go acc ("--note" : txt : rest) =
    let s = T.strip (pack txt)
     in go acc{optNote = if T.null s then Nothing else Just s} rest
  go acc ("--code" : c : rest) =
    let s = T.strip (pack c)
     in if T.length s >= 4 && T.length s <= 64
          then go acc{optCode = Just s} rest
          else Left "--code must be between 4 and 64 characters"
  go _ (flag : _) = Left ("Unknown option: " ++ flag)

generateReadableInviteCode :: IO Text
generateReadableInviteCode = do
  let alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
      n = length alphabet
  bs <- getRandomBytes 8 :: IO BS.ByteString
  let chars = [alphabet !! (fromIntegral b `mod` n) | b <- BS.unpack bs]
      (p1, p2) = splitAt 4 chars
  pure (pack ("WNK-" ++ p1 ++ "-" ++ p2))

createInviteCmd :: P.Pool -> [String] -> IO ()
createInviteCmd pool args =
  case parseInviteOpts args of
    Left err -> die ("Invalid invite options: " ++ err)
    Right opts -> do
      code <- maybe generateReadableInviteCode pure opts.optCode
      now <- getCurrentTime
      let expAt = fmap (\d -> addUTCTime (fromIntegral d * 86400) now) opts.optDays
          row =
            InviteCode
              { code = code
              , maxUses = opts.optUses
              , usesCount = 0
              , expiresAt = expAt
              , revokedAt = Nothing
              , note = opts.optNote
              , createdBy = Nothing
              , createdAt = now
              }
      insertInviteCode row pool >>= \case
        Left e
          | classifyDbError e == UniqueViolation -> die ("Invite code already exists: " ++ T.unpack code)
          | otherwise -> die ("Could not create invite code: " ++ show (classifyDbError e))
        Right () -> putStrLn (T.unpack code)

sendInviteCmd :: C.Config -> P.Pool -> Text -> [String] -> IO ()
sendInviteCmd conf pool rawEmail args = do
  let recipient = T.strip rawEmail
  case T.splitOn "@" recipient of
    [localPart, domainPart]
      | not (T.null localPart)
          && T.isInfixOf "." domainPart
          && not (T.any (<= ' ') recipient) ->
          pure ()
    _ -> die ("Invalid recipient email address: " ++ T.unpack recipient)
  opts <- either (\e -> die ("Invalid invite options: " ++ e)) pure (parseInviteOpts args)
  code <- maybe generateReadableInviteCode pure opts.optCode
  now <- getCurrentTime
  let expAt = fmap (\d -> addUTCTime (fromIntegral d * 86400) now) opts.optDays
      effectiveNote = Just (fromMaybe ("Invited " <> recipient) opts.optNote)
      row =
        InviteCode
          { code = code
          , maxUses = opts.optUses
          , usesCount = 0
          , expiresAt = expAt
          , revokedAt = Nothing
          , note = effectiveNote
          , createdBy = Nothing
          , createdAt = now
          }
  insertInviteCode row pool >>= \case
    Left e
      | classifyDbError e == UniqueViolation -> die ("Invite code already exists: " ++ T.unpack code)
      | otherwise -> die ("Could not create invite code: " ++ show (classifyDbError e))
    Right () -> pure ()
  emailConf <- makeEmailConfig conf
  tlsManager <- newTlsManager
  emailEnv <- newEmailEnv tlsManager emailConf
  sendInviteEmail emailEnv recipient code opts.optDays >>= \case
    Right () ->
      putStrLn ("Created invite " ++ T.unpack code ++ " and sent invitation email to " ++ T.unpack recipient)
    Left err ->
      die ("Created invite " ++ T.unpack code ++ ", but failed to send email: " ++ T.unpack err)

listInvitesCmd :: P.Pool -> IO ()
listInvitesCmd pool = do
  now <- getCurrentTime
  listInviteCodes pool >>= \case
    Left e -> die ("Could not list invite codes: " ++ show (classifyDbError e))
    Right [] -> putStrLn "No invite codes."
    Right rows -> mapM_ (putStrLn . formatInvite now) rows
 where
  formatInvite :: UTCTime -> InviteCode Result -> String
  formatInvite now r =
    let status
          | maybe False (const True) r.revokedAt = "revoked"
          | maybe False (<= now) r.expiresAt = "expired"
          | r.usesCount >= r.maxUses = "exhausted"
          | otherwise = "active"
        notePart = maybe "" (\n -> "  note=" ++ T.unpack n) r.note
     in T.unpack r.code
          ++ "  [" ++ status ++ "]"
          ++ "  uses=" ++ show r.usesCount ++ "/" ++ show r.maxUses
          ++ notePart

revokeInviteCmd :: P.Pool -> Text -> IO ()
revokeInviteCmd pool code = do
  now <- getCurrentTime
  revokeInviteCode code now pool >>= \case
    Left e -> die ("Could not revoke invite code: " ++ show (classifyDbError e))
    Right [] -> die ("No active invite code matching " ++ T.unpack code)
    Right (c : _) -> putStrLn ("Revoked invite code " ++ T.unpack c)

-- -------------------------------------------------------------- FX admin

fxSnapshotCmd :: C.Config -> P.Pool -> IO ()
fxSnapshotCmd conf pool = do
  fxConf <- makeFxConfig conf
  tlsManager <- newTlsManager
  fxEnv <- newFxEnv pool tlsManager fxConf
  syncTodaySnapshot fxEnv >>= \case
    Left err -> die ("Could not sync FX snapshot: " ++ T.unpack err)
    Right snap ->
      putStrLn $
        "Persisted FX snapshot for "
          ++ show snap.asOf
          ++ " from "
          ++ T.unpack snap.source
          ++ " ("
          ++ show (Map.size snap.perUsdRates)
          ++ " currencies)"

fxBackfillCmd :: C.Config -> P.Pool -> [String] -> IO ()
fxBackfillCmd conf pool args = do
  (fromDay, toDay) <- parseBackfillArgs args
  if fromDay > toDay
    then die "--from date must be on or before --to date"
    else do
      fxConf <- makeFxConfig conf
      tlsManager <- newTlsManager
      fxEnv <- newFxEnv pool tlsManager fxConf
      (fetched, skipped, failed) <- backfillDateRange fxEnv fromDay toDay
      putStrLn $
        "FX backfill "
          ++ show fromDay
          ++ " .. "
          ++ show toDay
          ++ ": fetched="
          ++ show fetched
          ++ ", skipped="
          ++ show skipped
          ++ ", failed="
          ++ show failed
 where
  parseBackfillArgs :: [String] -> IO (Day, Day)
  parseBackfillArgs = go Nothing Nothing
   where
    go (Just f) (Just t) [] = pure (f, t)
    go _ _ [] = die "Usage: wanaka-personal-financial-backend fx backfill --from YYYY-MM-DD --to YYYY-MM-DD"
    go _ mT ("--from" : s : rest) = case iso8601ParseM s of
      Just d -> go (Just d) mT rest
      Nothing -> die ("Invalid --from date (expected YYYY-MM-DD): " ++ s)
    go mF _ ("--to" : s : rest) = case iso8601ParseM s of
      Just d -> go mF (Just d) rest
      Nothing -> die ("Invalid --to date (expected YYYY-MM-DD): " ++ s)
    go _ _ (flag : _) = die ("Unknown fx backfill option: " ++ flag)

-- ---------------------------------------------------------- DB migrations

resolveMigrationsDir :: C.Config -> Maybe FilePath -> IO FilePath
resolveMigrationsDir conf mFlagDir = do
  envDir <- lookupNonEmptyEnv "MIGRATIONS_DIR"
  confDir <- C.lookup conf "database.migrations_dir" :: IO (Maybe FilePath)
  pure $ case mFlagDir of
    Just d -> d
    Nothing -> case envDir of
      Just d -> d
      Nothing -> fromMaybe "db/migrations" confDir

parseMigrateDirArg :: String -> [String] -> IO (Maybe FilePath)
parseMigrateDirArg _ [] = pure Nothing
parseMigrateDirArg _ ["--dir", dir] = pure (Just dir)
parseMigrateDirArg subcmd _ =
  die ("Usage: wanaka-personal-financial-backend migrate " ++ subcmd ++ " [--dir PATH]")

migrateUpCmd :: C.Config -> P.Pool -> [String] -> IO ()
migrateUpCmd conf pool args = do
  mFlagDir <- parseMigrateDirArg "up" args
  dir <- resolveMigrationsDir conf mFlagDir
  runMigrationsUp dir pool >>= \case
    Left err -> die ("Migration failed: " ++ T.unpack err)
    Right res ->
      if null res.newlyApplied
        then
          putStrLn $
            "Database is already up to date ("
              ++ show res.totalApplied
              ++ " migrations applied)."
        else do
          mapM_
            ( \a ->
                putStrLn $
                  "  [applied] "
                    ++ T.unpack a.version
                    ++ "_"
                    ++ T.unpack a.name
                    ++ ".sql ("
                    ++ show a.executionMs
                    ++ "ms)"
            )
            res.newlyApplied
          putStrLn $
            "Applied "
              ++ show (length res.newlyApplied)
              ++ " migration(s) ("
              ++ show res.totalApplied
              ++ " total)."

migrateStatusCmd :: C.Config -> P.Pool -> [String] -> IO ()
migrateStatusCmd conf pool args = do
  mFlagDir <- parseMigrateDirArg "status" args
  dir <- resolveMigrationsDir conf mFlagDir
  getMigrationStatus dir pool >>= \case
    Left err -> die ("Could not read migration status: " ++ T.unpack err)
    Right (entries, orphans) -> do
      let hasMismatch = any (\(_, st) -> case st of StatusChecksumMismatch _ _ -> True; _ -> False) entries
      mapM_ printEntry entries
      mapM_
        ( \a ->
            putStrLn $
              "  [missing-file] "
                ++ T.unpack a.version
                ++ "_"
                ++ T.unpack a.name
                ++ ".sql (applied "
                ++ show a.appliedAt
                ++ ")"
        )
        orphans
      if hasMismatch
        then die "One or more applied migrations have checksum mismatches."
        else pure ()
  where
    printEntry :: (MigrationFile, MigrationStatus) -> IO ()
    printEntry (f, st) =
      putStrLn $ case st of
        StatusApplied a ->
          "  [applied]  " ++ f.filename ++ " (" ++ show a.executionMs ++ "ms, " ++ show a.appliedAt ++ ")"
        StatusPending ->
          "  [pending]  " ++ f.filename
        StatusChecksumMismatch a actual ->
          "  [MISMATCH] "
            ++ f.filename
            ++ " (db="
            ++ T.unpack (T.take 12 a.checksum)
            ++ " disk="
            ++ T.unpack (T.take 12 actual)
            ++ ")"
