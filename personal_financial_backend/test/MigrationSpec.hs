module MigrationSpec (spec) where

import qualified Data.ByteString.Char8 as BS8
import qualified Data.Text as T
import Data.Time (UTCTime (..), fromGregorian)
import Test.Hspec

import Migration
  ( AppliedMigration (..),
    MigrationFile (..),
    MigrationStatus (..),
    computeMigrationStatus,
    loadMigrationsFromDir,
    parseMigrationFilename,
    planMigrations,
    sha256Hex,
  )

spec :: Spec
spec = describe "Migration" $ do
  let t0 = UTCTime (fromGregorian 2026 12 18) 36000

  describe "parseMigrationFilename" $ do
    it "parses valid NNNN_slug.sql filenames (ignoring directory prefix)" $ do
      parseMigrationFilename "0001_initial_schema.sql" `shouldBe` Right ("0001", "initial_schema")
      parseMigrationFilename "db/migrations/0006_fx_rate_snapshots.sql" `shouldBe` Right ("0006", "fx_rate_snapshots")
      parseMigrationFilename "0010_add-index.sql" `shouldBe` Right ("0010", "add-index")

    it "rejects malformed filenames" $ do
      parseMigrationFilename "2026-12-nudges.sql" `shouldSatisfy` isLeft
      parseMigrationFilename "0001.sql" `shouldSatisfy` isLeft
      parseMigrationFilename "0001_.sql" `shouldSatisfy` isLeft
      parseMigrationFilename "0001_initial.txt" `shouldSatisfy` isLeft
      parseMigrationFilename "abc_initial.sql" `shouldSatisfy` isLeft
      parseMigrationFilename "0001_bad name.sql" `shouldSatisfy` isLeft

  describe "sha256Hex" $ do
    it "matches standard SHA-256 test vector" $ do
      sha256Hex (BS8.pack "abc")
        `shouldBe` "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"

  describe "loadMigrationsFromDir" $ do
    it "loads, validates, and sorts all shipped SQL migrations in db/migrations" $ do
      res <- loadMigrationsFromDir "db/migrations"
      case res of
        Left err -> expectationFailure ("expected valid migrations, got: " <> T.unpack err)
        Right files -> do
          map (.version) files `shouldBe` ["0001", "0002", "0003", "0004", "0005", "0006"]
          map (.filename) files
            `shouldBe` [ "0001_initial_schema.sql",
                         "0002_nudges.sql",
                         "0003_asset_quantity.sql",
                         "0004_multiple_valuations_per_day.sql",
                         "0005_account_lifecycle.sql",
                         "0006_fx_rate_snapshots.sql"
                       ]
          all ((== 64) . T.length . (.checksum)) files `shouldBe` True

    it "returns an error when the directory does not exist" $ do
      res <- loadMigrationsFromDir "db/does-not-exist"
      res `shouldSatisfy` isLeft

  describe "planMigrations and computeMigrationStatus" $ do
    let m1 = MigrationFile "0001" "init" "0001_init.sql" (sha256Hex "SELECT 1;") "SELECT 1;"
        m2 = MigrationFile "0002" "next" "0002_next.sql" (sha256Hex "SELECT 2;") "SELECT 2;"
        m3 = MigrationFile "0003" "more" "0003_more.sql" (sha256Hex "SELECT 3;") "SELECT 3;"
        a1 = AppliedMigration "0001" "init" m1.checksum t0 5
        a2 = AppliedMigration "0002" "next" m2.checksum t0 3

    it "returns only pending migrations in ascending order" $ do
      planMigrations [m1, m2, m3] [] `shouldBe` Right [m1, m2, m3]
      planMigrations [m1, m2, m3] [a1] `shouldBe` Right [m2, m3]
      planMigrations [m1, m2, m3] [a1, a2] `shouldBe` Right [m3]
      planMigrations [m1, m2] [a1, a2] `shouldBe` Right []

    it "fails with a descriptive drift error when an applied migration checksum changed" $ do
      let editedM1 = MigrationFile "0001" "init" "0001_init.sql" (sha256Hex "SELECT 999;") "SELECT 999;"
      case planMigrations [editedM1, m2] [a1] of
        Right _ -> expectationFailure "expected checksum mismatch error"
        Left err -> T.unpack err `shouldContain` "Checksum mismatch"

    it "reports applied, pending, checksum mismatch, and orphan applied rows" $ do
      let editedM2 = MigrationFile "0002" "next" "0002_next.sql" (sha256Hex "SELECT 999;") "SELECT 999;"
          orphan = AppliedMigration "9999" "removed" "deadbeef" t0 1
          (entries, orphans) = computeMigrationStatus [m1, editedM2, m3] [a1, a2, orphan]
      entries
        `shouldBe` [ (m1, StatusApplied a1),
                     (editedM2, StatusChecksumMismatch a2 editedM2.checksum),
                     (m3, StatusPending)
                   ]
      orphans `shouldBe` [orphan]

isLeft :: Either a b -> Bool
isLeft (Left _) = True
isLeft (Right _) = False
