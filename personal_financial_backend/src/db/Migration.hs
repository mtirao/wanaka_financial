-- | Tracked, idempotent PostgreSQL schema migrations.
--
-- Migration files follow the @NNNN_short_name.sql@ naming convention, are sorted
-- lexicographically by version prefix, checksummed with SHA-256 for drift detection,
-- and applied inside a single PostgreSQL transaction protected by a transaction-scoped
-- advisory lock (@pg_advisory_xact_lock@).
module Migration
  ( MigrationFile (..),
    AppliedMigration (..),
    MigrationStatus (..),
    MigrationRunResult (..),
    -- * Pure parsing, hashing & planning (unit-testable without a DB)
    parseMigrationFilename,
    sha256Hex,
    loadMigrationsFromDir,
    planMigrations,
    computeMigrationStatus,
    -- * Database runners
    runMigrationsUp,
    getMigrationStatus,
  )
where

import Crypto.Hash (Digest, SHA256, hash)
import Data.ByteArray.Encoding (Base (Base16), convertToBase)
import Data.ByteString (ByteString)
import qualified Data.ByteString as BS
import qualified Data.ByteString.Char8 as BS8
import Data.Char (isAlphaNum, isDigit, isSpace)
import Data.Functor.Contravariant ((>$<))
import Data.Int (Int32)
import Data.List (sortOn)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as T
import Data.Text.Encoding (decodeUtf8, decodeUtf8With)
import Data.Text.Encoding.Error (lenientDecode)
import Data.Time (UTCTime)
import qualified Hasql.Decoders as Dec
import qualified Hasql.Encoders as Enc
import Hasql.Pool (Pool, UsageError (..), use)
import qualified Hasql.Session as S
import Hasql.Statement (Statement (..))
import qualified Hasql.Transaction as Tx
import qualified Hasql.Transaction.Sessions as TxS
import System.Directory (doesDirectoryExist, doesFileExist, listDirectory)
import System.FilePath (takeExtension, takeFileName, (</>))

data MigrationFile = MigrationFile
  { version :: Text,
    name :: Text,
    filename :: FilePath,
    checksum :: Text,
    sqlBytes :: ByteString
  }
  deriving stock (Eq, Show)

data AppliedMigration = AppliedMigration
  { version :: Text,
    name :: Text,
    checksum :: Text,
    appliedAt :: UTCTime,
    executionMs :: Int32
  }
  deriving stock (Eq, Show)

data MigrationStatus
  = StatusApplied AppliedMigration
  | StatusPending
  | StatusChecksumMismatch AppliedMigration Text
  deriving stock (Eq, Show)

data MigrationRunResult = MigrationRunResult
  { newlyApplied :: [AppliedMigration],
    totalApplied :: Int
  }
  deriving stock (Eq, Show)

-- ---------------------------------------------------------------------- Pure

-- | Parse @NNNN_slug.sql@ into @(version, slug)@.
parseMigrationFilename :: FilePath -> Either Text (Text, Text)
parseMigrationFilename path =
  let base = takeFileName path
   in case T.stripSuffix ".sql" (T.pack base) of
        Nothing ->
          Left ("Migration file must end with .sql: " <> T.pack base)
        Just stem ->
          case T.breakOn "_" stem of
            (ver, rest)
              | T.null ver || not (T.all isDigit ver) ->
                  Left ("Migration filename must start with digits followed by '_': " <> T.pack base)
              | Just slug <- T.stripPrefix "_" rest,
                not (T.null slug),
                T.all (\c -> isAlphaNum c || c == '_' || c == '-') slug ->
                  Right (ver, slug)
              | otherwise ->
                  Left ("Invalid migration slug in filename: " <> T.pack base)

-- | Lowercase hex SHA-256 digest of raw migration bytes.
sha256Hex :: ByteString -> Text
sha256Hex bs =
  let digest = hash bs :: Digest SHA256
   in decodeUtf8 (convertToBase Base16 digest)

-- | Discover, validate, checksum, and sort all @*.sql@ files in @dir@.
loadMigrationsFromDir :: FilePath -> IO (Either Text [MigrationFile])
loadMigrationsFromDir dir = do
  exists <- doesDirectoryExist dir
  if not exists
    then pure (Left ("Migrations directory not found: " <> T.pack dir))
    else do
      entries <- listDirectory dir
      sqlEntries <- filterM (\f -> (&& takeExtension f == ".sql") <$> doesFileExist (dir </> f)) entries
      loaded <- traverse loadOne sqlEntries
      case sequence loaded of
        Left err -> pure (Left err)
        Right files ->
          let sorted = sortOn (\m -> (m.version, m.filename)) files
           in pure (checkDuplicateVersions sorted)
  where
    filterM :: Monad m => (a -> m Bool) -> [a] -> m [a]
    filterM _ [] = pure []
    filterM p (x : xs) = do
      keep <- p x
      rest <- filterM p xs
      pure (if keep then x : rest else rest)

    loadOne :: FilePath -> IO (Either Text MigrationFile)
    loadOne relName =
      case parseMigrationFilename relName of
        Left err -> pure (Left err)
        Right (ver, slug) -> do
          bytes <- BS.readFile (dir </> relName)
          if BS8.null (BS8.dropWhile isSpace bytes)
            then pure (Left ("Migration file is empty: " <> T.pack relName))
            else
              pure . Right $
                MigrationFile
                  { version = ver,
                    name = slug,
                    filename = relName,
                    checksum = sha256Hex bytes,
                    sqlBytes = bytes
                  }

    checkDuplicateVersions :: [MigrationFile] -> Either Text [MigrationFile]
    checkDuplicateVersions fs = go Nothing fs
      where
        go :: Maybe MigrationFile -> [MigrationFile] -> Either Text [MigrationFile]
        go _ [] = Right fs
        go (Just prev) (cur : _)
          | prev.version == cur.version =
              Left
                ( "Duplicate migration version "
                    <> cur.version
                    <> ": "
                    <> T.pack prev.filename
                    <> " and "
                    <> T.pack cur.filename
                )
        go _ (cur : rest) = go (Just cur) rest

-- | Validate that every applied migration still matches its file checksum on disk,
-- then return all pending migrations in ascending version order.
planMigrations :: [MigrationFile] -> [AppliedMigration] -> Either Text [MigrationFile]
planMigrations diskFiles applied = do
  let appliedMap = Map.fromList [(a.version, a) | a <- applied]
  validateChecksums appliedMap diskFiles
  pure [f | f <- diskFiles, Map.notMember f.version appliedMap]
  where
    validateChecksums :: Map.Map Text AppliedMigration -> [MigrationFile] -> Either Text ()
    validateChecksums _ [] = Right ()
    validateChecksums appliedMap (f : rest) =
      case Map.lookup f.version appliedMap of
        Just a
          | a.checksum /= f.checksum ->
              Left
                ( "Checksum mismatch for applied migration "
                    <> f.version
                    <> " ("
                    <> T.pack f.filename
                    <> "): database has "
                    <> a.checksum
                    <> ", file on disk has "
                    <> f.checksum
                    <> ". Do not edit an already-applied migration; create a new version instead."
                )
        _ -> validateChecksums appliedMap rest

-- | Pair each disk migration with its current status, plus any applied DB rows whose
-- files are no longer present on disk.
computeMigrationStatus ::
  [MigrationFile] ->
  [AppliedMigration] ->
  ([(MigrationFile, MigrationStatus)], [AppliedMigration])
computeMigrationStatus diskFiles applied =
  let appliedMap = Map.fromList [(a.version, a) | a <- applied]
      diskVersions = Map.fromList [(f.version, ()) | f <- diskFiles]
      statuses =
        [ ( f,
            case Map.lookup f.version appliedMap of
              Nothing -> StatusPending
              Just a
                | a.checksum == f.checksum -> StatusApplied a
                | otherwise -> StatusChecksumMismatch a f.checksum
          )
        | f <- diskFiles
        ]
      orphans = [a | a <- applied, Map.notMember a.version diskVersions]
   in (statuses, orphans)

-- ------------------------------------------------------------------ Database

advisoryLockSql :: ByteString
advisoryLockSql = "SELECT pg_advisory_xact_lock(734098213)"

createSchemaMigrationsSql :: ByteString
createSchemaMigrationsSql =
  BS8.unlines
    [ "CREATE TABLE IF NOT EXISTS schema_migrations (",
      "    version      text        PRIMARY KEY,",
      "    name         text        NOT NULL,",
      "    checksum     text        NOT NULL,",
      "    applied_at   timestamptz NOT NULL DEFAULT now(),",
      "    execution_ms integer     NOT NULL CHECK (execution_ms >= 0)",
      ");"
    ]

tableExistsStmt :: Statement () Bool
tableExistsStmt =
  Statement
    "SELECT to_regclass(current_schema() || '.schema_migrations') IS NOT NULL"
    Enc.noParams
    (Dec.singleRow (Dec.column (Dec.nonNullable Dec.bool)))
    False

selectAppliedStmt :: Statement () [AppliedMigration]
selectAppliedStmt =
  Statement
    "SELECT version, name, checksum, applied_at, execution_ms FROM schema_migrations ORDER BY version ASC"
    Enc.noParams
    (Dec.rowList decodeApplied)
    False

getClockTimestampStmt :: Statement () UTCTime
getClockTimestampStmt =
  Statement
    "SELECT clock_timestamp()"
    Enc.noParams
    (Dec.singleRow (Dec.column (Dec.nonNullable Dec.timestamptz)))
    False

insertAppliedStmt :: Statement (Text, Text, Text, UTCTime) AppliedMigration
insertAppliedStmt =
  Statement
    ( BS8.unlines
        [ "INSERT INTO schema_migrations (version, name, checksum, applied_at, execution_ms)",
          "VALUES (",
          "    $1,",
          "    $2,",
          "    $3,",
          "    clock_timestamp(),",
          "    GREATEST(0, FLOOR(EXTRACT(EPOCH FROM (clock_timestamp() - $4)) * 1000))::int4",
          ")",
          "RETURNING version, name, checksum, applied_at, execution_ms"
        ]
    )
    enc
    (Dec.singleRow decodeApplied)
    False
  where
    enc =
      ((\(v, _, _, _) -> v) >$< Enc.param (Enc.nonNullable Enc.text))
        <> ((\(_, n, _, _) -> n) >$< Enc.param (Enc.nonNullable Enc.text))
        <> ((\(_, _, c, _) -> c) >$< Enc.param (Enc.nonNullable Enc.text))
        <> ((\(_, _, _, t) -> t) >$< Enc.param (Enc.nonNullable Enc.timestamptz))

decodeApplied :: Dec.Row AppliedMigration
decodeApplied =
  AppliedMigration
    <$> Dec.column (Dec.nonNullable Dec.text)
    <*> Dec.column (Dec.nonNullable Dec.text)
    <*> Dec.column (Dec.nonNullable Dec.text)
    <*> Dec.column (Dec.nonNullable Dec.timestamptz)
    <*> Dec.column (Dec.nonNullable Dec.int4)

-- | Apply all pending migrations inside a single PostgreSQL transaction protected
-- by @pg_advisory_xact_lock@. Rolls back completely on any SQL failure or checksum drift.
runMigrationsUp :: FilePath -> Pool -> IO (Either Text MigrationRunResult)
runMigrationsUp dir pool =
  loadMigrationsFromDir dir >>= \case
    Left err -> pure (Left err)
    Right diskFiles ->
      use pool (TxS.transaction TxS.ReadCommitted TxS.Write (migrateTx diskFiles)) >>= \case
        Left usageErr -> pure (Left (formatUsageError usageErr))
        Right res -> pure res
  where
    migrateTx :: [MigrationFile] -> Tx.Transaction (Either Text MigrationRunResult)
    migrateTx diskFiles = do
      Tx.sql advisoryLockSql
      Tx.sql createSchemaMigrationsSql
      applied <- Tx.statement () selectAppliedStmt
      case planMigrations diskFiles applied of
        Left err -> pure (Left err)
        Right pending -> do
          newly <- traverse applyOne pending
          pure . Right $
            MigrationRunResult
              { newlyApplied = newly,
                totalApplied = length applied + length newly
              }

    applyOne :: MigrationFile -> Tx.Transaction AppliedMigration
    applyOne m = do
      t0 <- Tx.statement () getClockTimestampStmt
      Tx.sql m.sqlBytes
      Tx.statement (m.version, m.name, m.checksum, t0) insertAppliedStmt

-- | Read-only inspection of migration state. Safe to run before @schema_migrations@ exists.
getMigrationStatus ::
  FilePath ->
  Pool ->
  IO (Either Text ([(MigrationFile, MigrationStatus)], [AppliedMigration]))
getMigrationStatus dir pool =
  loadMigrationsFromDir dir >>= \case
    Left err -> pure (Left err)
    Right diskFiles ->
      use pool readAppliedSession >>= \case
        Left usageErr -> pure (Left (formatUsageError usageErr))
        Right applied -> pure (Right (computeMigrationStatus diskFiles applied))
  where
    readAppliedSession :: S.Session [AppliedMigration]
    readAppliedSession = do
      exists <- S.statement () tableExistsStmt
      if exists
        then S.statement () selectAppliedStmt
        else pure []

formatUsageError :: UsageError -> Text
formatUsageError (SessionUsageError (S.QueryError _ _ (S.ResultError (S.ServerError code msg mDetail _ _)))) =
  let detailPart = maybe "" (\d -> " (" <> decodeUtf8With lenientDecode d <> ")") mDetail
   in "PostgreSQL error "
        <> decodeUtf8With lenientDecode code
        <> ": "
        <> decodeUtf8With lenientDecode msg
        <> detailPart
formatUsageError err = "Database error: " <> T.pack (show err)
