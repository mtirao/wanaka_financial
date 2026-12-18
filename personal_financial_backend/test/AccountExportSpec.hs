module AccountExportSpec (spec) where

import Data.Aeson (encode)
import qualified Data.ByteString.Lazy.Char8 as BL8
import Data.List (isInfixOf)
import qualified Data.Map.Strict as Map
import Data.Maybe (isJust, isNothing)
import Data.Time (UTCTime (..), fromGregorian)
import qualified Data.UUID as UUID
import Test.Hspec

import AccountExportController (buildAccountExport, exportFilename)
import AccountExportDTO
import ExpenseDTO (ExpenseDTO (..))
import HoldingDTO (AssetDTO (..))
import qualified InvestorProfileDTO as IP
import NudgeDTO (NudgeLogDTO (..))
import PreferencesDTO (Preferences (..), defaultPreferences)
import ProfileDTO (ProfileDTO (..))
import ShoppingDTO (ShoppingListDetailDTO (..), StoreDTO (..))
import Tables

spec :: Spec
spec = describe "AccountExport (GDPR data portability)" $ do
  let day = fromGregorian 2026 12 18
      ts = UTCTime day 3600
      assetId1 = UUID.fromWords 1 0 0 1
      valId1 = UUID.fromWords 2 0 0 1
      valId2 = UUID.fromWords 2 0 0 2
      expId1 = UUID.fromWords 3 0 0 1
      storeId1 = UUID.fromWords 4 0 0 1
      prodId1 = UUID.fromWords 5 0 0 1
      listId1 = UUID.fromWords 6 0 0 1
      itemId1 = UUID.fromWords 7 0 0 1
      nudgeId1 = UUID.fromWords 8 0 0 1

      sampleUser =
        User
          { userId = "user-123",
            username = "alice@example.com",
            passwordHash = "$2b$10$SUPER_SECRET_BCRYPT_HASH_NEVER_EXPORT",
            status = "enabled",
            emailVerifiedAt = Just ts,
            createdAt = ts
          }

  it "formats attachment filenames with UTC YYYY-MM-DD" $ do
    exportFilename ts `shouldBe` "wanaka-account-export-2026-12-18.json"

  it "builds an empty-account export with default preferences and no secrets" $ do
    let out =
          buildAccountExport
            ts
            sampleUser
            Nothing
            Nothing
            Nothing
            []
            []
            []
            Map.empty
            []
            []
            []
            []
            Nothing
            []
        rawJson = BL8.unpack (encode out)
    out.schemaVersion `shouldBe` exportSchemaVersion
    out.exportedAt `shouldBe` ts
    out.account.key `shouldBe` "user-123"
    out.account.username `shouldBe` "alice@example.com"
    out.account.emailVerified `shouldBe` True
    out.profile `shouldSatisfy` isNothing
    out.preferences `shouldBe` defaultPreferences
    out.investorProfile `shouldSatisfy` isNothing
    out.assets `shouldBe` []
    out.valuations `shouldBe` []
    out.expenses `shouldBe` []
    out.shopping.stores `shouldBe` []
    out.shopping.products `shouldBe` []
    out.shopping.lists `shouldBe` []
    out.nudges.goal `shouldSatisfy` isNothing
    out.nudges.logs `shouldBe` []
    rawJson `shouldSatisfy` (not . isInfixOf "SUPER_SECRET_BCRYPT_HASH")
    rawJson `shouldSatisfy` (not . isInfixOf "passwordHash")

  it "assembles all user-owned domains and preserves cross-entity links" $ do
    let profRow =
          Profile
            { userId = "user-123",
              firstName = "Alice",
              lastName = "Smith",
              email = "alice@example.com",
              cellPhone = "",
              phone = "",
              gender = "",
              address = "123 Main St",
              city = "Buenos Aires"
            }
        prefRow = Preference {userId = "user-123", baseCurrency = "EUR", updatedAt = ts}
        invRow =
          InvestorProfile
            { userId = "user-123",
              timeHorizonYears = 15,
              emergencyFundMonths = 6,
              investableAmount = 25000,
              monthlyContribution = 500,
              currency = "EUR",
              experienceLevel = "intermediate",
              maxAcceptableLossPct = 20,
              marketDropReaction = "hold",
              esgPreference = True,
              capacityScore = 80,
              toleranceScore = 65,
              riskScore = 65,
              riskTier = "growth",
              equitiesPct = 80,
              fixedIncomePct = 15,
              alternativesPct = 5,
              cashPct = 0,
              createdAt = ts,
              updatedAt = ts
            }
        assetRow =
          Asset
            { assetId = assetId1,
              userId = "user-123",
              kind = "asset",
              name = "AAPL",
              category = "equity",
              currency = "USD",
              notes = Just "Long term",
              quantity = Just 10,
              createdAt = ts,
              updatedAt = ts
            }
        v1 = Valuation {valuationId = valId1, assetId = assetId1, value = 180, valuedAt = fromGregorian 2026 12 1, note = Nothing, createdAt = ts}
        v2 = Valuation {valuationId = valId2, assetId = assetId1, value = 200, valuedAt = day, note = Just "Market close", createdAt = ts}
        expRow =
          Expense
            { expenseId = expId1,
              userId = "user-123",
              date = day,
              spentTime = Just "14:30",
              amount = 42.5,
              currency = "EUR",
              category = "groceries",
              description = Just "Supermarket",
              createdAt = ts,
              updatedAt = ts
            }
        storeRow =
          Store
            { storeId = storeId1,
              userId = "user-123",
              name = "Corner Market",
              address = Just "456 Oak Ave",
              latitude = Just (-34.6037),
              longitude = Just (-58.3816),
              createdAt = ts,
              updatedAt = ts
            }
        prodRow =
          Product
            { productId = prodId1,
              userId = "user-123",
              name = "Coffee Beans",
              brand = Just "Roasters",
              presentation = Just "500g",
              defaultUnit = "kg",
              createdAt = ts,
              updatedAt = ts
            }
        listRow =
          ShoppingList
            { shoppingListId = listId1,
              userId = "user-123",
              storeId = storeId1,
              title = Just "Weekly run",
              shoppingDate = day,
              currency = "EUR",
              category = "groceries",
              status = "completed",
              expenseId = Just expId1,
              notes = Nothing,
              createdAt = ts,
              updatedAt = ts,
              completedAt = Just ts
            }
        itemRow =
          ShoppingListItem
            { itemId = itemId1,
              shoppingListId = listId1,
              productId = prodId1,
              unit = "kg",
              quantity = 0.5,
              unitPrice = Just 85,
              totalPrice = Just 42.5,
              purchased = True,
              notes = Nothing,
              position = 0,
              createdAt = ts,
              updatedAt = ts
            }
        goalRow =
          NudgeGoal
            { userId = "user-123",
              goalName = "Emergency Buffer",
              targetAmount = 5000,
              currentAmount = 1200,
              rescuedCashTotal = 150,
              currency = "EUR",
              targetCategories = "dining,shopping",
              notificationsEnabled = True,
              createdAt = ts,
              updatedAt = ts
            }
        nudgeRow =
          NudgeLog
            { nudgeId = nudgeId1,
              userId = "user-123",
              criticalDay = "Friday",
              criticalCategory = "dining",
              criticalHour = 20,
              triggerDay = "Friday",
              triggerHour = 19,
              triggerMinute = 30,
              vulnerabilityScore = 0.88,
              nudgeMessage = "Pause before dining out tonight.",
              estimatedSaved = 40,
              currency = "EUR",
              outcome = "avoided",
              actualSaved = Just 45,
              createdAt = ts,
              resolvedAt = Just ts
            }
        out =
          buildAccountExport
            ts
            sampleUser
            (Just profRow)
            (Just prefRow)
            (Just invRow)
            [assetRow]
            [v1, v2]
            [expRow]
            (Map.singleton expId1 listId1)
            [storeRow]
            [prodRow]
            [listRow]
            [itemRow]
            (Just goalRow)
            [nudgeRow]
    fmap (.firstName) out.profile `shouldBe` Just "Alice"
    out.preferences `shouldBe` Preferences {baseCurrency = "EUR"}
    fmap (.riskTier) out.investorProfile `shouldBe` Just IP.Growth
    length out.assets `shouldBe` 1
    case out.assets of
      [a] -> do
        a.currentValue `shouldBe` 200
        a.previousValue `shouldBe` Just 180
      _ -> expectationFailure "expected 1 asset"
    length out.valuations `shouldBe` 2
    case out.expenses of
      [e] -> e.shoppingListId `shouldBe` Just listId1
      _ -> expectationFailure "expected 1 expense"
    length out.shopping.stores `shouldBe` 1
    length out.shopping.products `shouldBe` 1
    case out.shopping.lists of
      [lst] -> do
        lst.store.name `shouldBe` "Corner Market"
        length lst.items `shouldBe` 1
        lst.totalAmount `shouldBe` 42.5
      _ -> expectationFailure "expected 1 shopping list"
    out.nudges.goal `shouldSatisfy` isJust
    length out.nudges.logs `shouldBe` 1
    case out.nudges.logs of
      [l] -> l.outcome `shouldBe` "avoided"
      _ -> expectationFailure "expected 1 nudge log"
    let rawJson = BL8.unpack (encode out)
    rawJson `shouldSatisfy` (not . isInfixOf "SUPER_SECRET_BCRYPT_HASH")
