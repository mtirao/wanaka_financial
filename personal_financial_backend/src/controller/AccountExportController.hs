-- | Self-service GDPR data export (@GET /api/account/export@).
-- Returns a portable JSON archive of all records owned by the authenticated user.
-- Intentionally ungated by the investor-profile review policy.
module AccountExportController
  ( AccountExportHeaders,
    exportAccountHandler,
    -- * Pure helpers (exported for unit tests)
    buildAccountExport,
    exportFilename,
  )
where

import Control.Monad.IO.Class (liftIO)
import qualified Data.Map.Strict as Map
import Data.Maybe (isJust, listToMaybe, mapMaybe)
import Data.Text (Text)
import qualified Data.Text as T
import Data.Time (UTCTime (..), defaultTimeLocale, formatTime, getCurrentTime)
import Data.UUID (UUID)
import Hasql.Pool (Pool)
import Rel8 (Result)
import Servant

import AccountExportDTO
import ApiError (throwApiError)
import DbRun (runDb)
import ExpenseController (toExpenseDTOWithList)
import ExpenseRepo (findExpenseShoppingListMap, listExpenses)
import HoldingController (toAssetDTO, toValuationDTO)
import HoldingRepo (listAssets, listValuationsOfUser)
import qualified InvestorProfileController as IPC
import InvestorProfileRepo (findInvestorProfile)
import NudgeController (toGoalDTO, toLogDTO)
import NudgeRepo (findNudgeGoal, listNudges)
import PreferenceRepo (findPreferences)
import PreferencesDTO (Preferences (..), defaultPreferences)
import qualified ProfileController as PC
import ProfileRepo (findProfile)
import Session (CurrentUser (..))
import ShoppingController (toItemDTO, toListDetailDTO, toProductDTO, toStoreDTO)
import ShoppingRepo
  ( listItemsOfUser,
    listProducts,
    listShoppingLists,
    listStores,
  )
import Tables
import UserRepo (findUserById)

-- | Response headers for portable JSON downloads (never cached by proxies).
type AccountExportHeaders a =
  Headers
    '[ Header "Content-Disposition" Text,
       Header "Cache-Control" Text
     ]
    a

-- | Filename used in the @Content-Disposition@ attachment header.
exportFilename :: UTCTime -> Text
exportFilename now =
  "wanaka-account-export-" <> T.pack (formatTime defaultTimeLocale "%Y-%m-%d" (utctDay now)) <> ".json"

-- | GET /api/account/export
exportAccountHandler :: Pool -> CurrentUser -> Handler (AccountExportHeaders AccountExportDTO)
exportAccountHandler pool cu = do
  let owner = cu.userId
  userRow <-
    runDb "USER" (findUserById owner pool) >>= \case
      (u : _) -> pure u
      [] -> throwApiError err401 "UNAUTHORIZED" "Sign in to continue."
  now <- liftIO getCurrentTime
  mProf <- listToMaybe <$> runDb "PROFILE" (findProfile owner pool)
  mPref <- listToMaybe <$> runDb "PREFERENCES" (findPreferences owner pool)
  mInv <- listToMaybe <$> runDb "INVESTOR_PROFILE" (findInvestorProfile owner pool)
  assetRows <- runDb "ASSET" (listAssets owner Nothing pool)
  valRows <- runDb "VALUATION" (listValuationsOfUser owner pool)
  expRows <- runDb "EXPENSE" (listExpenses owner Nothing Nothing pool)
  expListLinks <- runDb "SHOPPING_LIST" (findExpenseShoppingListMap owner pool)
  storeRows <- runDb "STORE" (listStores owner pool)
  productRows <- runDb "PRODUCT" (listProducts owner pool)
  listRows <- runDb "SHOPPING_LIST" (listShoppingLists owner Nothing Nothing Nothing Nothing pool)
  itemRows <- runDb "SHOPPING_ITEM" (listItemsOfUser owner pool)
  mNudgeGoal <- listToMaybe <$> runDb "NUDGE_GOAL" (findNudgeGoal owner pool)
  nudgeLogRows <- runDb "NUDGE" (listNudges owner Nothing pool)
  let payload =
        buildAccountExport
          now
          userRow
          mProf
          mPref
          mInv
          assetRows
          valRows
          expRows
          expListLinks
          storeRows
          productRows
          listRows
          itemRows
          mNudgeGoal
          nudgeLogRows
      disposition = "attachment; filename=\"" <> exportFilename now <> "\""
  pure (addHeader disposition (addHeader "no-store" payload))

-- | Pure assembly of 'AccountExportDTO' from user-scoped database rows.
buildAccountExport ::
  UTCTime ->
  User Result ->
  Maybe (Profile Result) ->
  Maybe (Preference Result) ->
  Maybe (InvestorProfile Result) ->
  [Asset Result] ->
  [Valuation Result] ->
  [Expense Result] ->
  Map.Map UUID UUID ->
  [Store Result] ->
  [Product Result] ->
  [ShoppingList Result] ->
  [ShoppingListItem Result] ->
  Maybe (NudgeGoal Result) ->
  [NudgeLog Result] ->
  AccountExportDTO
buildAccountExport
  now
  userRow
  mProf
  mPref
  mInv
  assetRows
  valRows
  expRows
  expListLinks
  storeRows
  productRows
  listRows
  itemRows
  mNudgeGoal
  nudgeLogRows =
    AccountExportDTO
      { schemaVersion = exportSchemaVersion,
        exportedAt = now,
        account =
          ExportAccountDTO
            { key = userRow.userId,
              username = userRow.username,
              status = userRow.status,
              emailVerified = isJust userRow.emailVerifiedAt,
              emailVerifiedAt = userRow.emailVerifiedAt,
              createdAt = userRow.createdAt
            },
        profile = fmap PC.toDTO mProf,
        preferences = maybe defaultPreferences (\p -> Preferences {baseCurrency = p.baseCurrency}) mPref,
        investorProfile = mInv >>= IPC.toDTO now,
        assets = [toAssetDTO a (Map.findWithDefault [] a.assetId valsByAsset) | a <- assetRows],
        valuations = map toValuationDTO valRows,
        expenses = [toExpenseDTOWithList (Map.lookup e.expenseId expListLinks) e | e <- expRows],
        shopping =
          ExportShoppingDTO
            { stores = storeDtos,
              products = productDtos,
              lists = listDetailDtos
            },
        nudges =
          ExportNudgesDTO
            { goal = fmap toGoalDTO mNudgeGoal,
              logs = map toLogDTO nudgeLogRows
            }
      }
    where
      valsByAsset :: Map.Map UUID [Valuation Result]
      valsByAsset = Map.fromListWith (++) [(v.assetId, [v]) | v <- valRows]

      storeDtos = map toStoreDTO storeRows
      storeMap = Map.fromList [(s.storeId, toStoreDTO s) | s <- storeRows]

      productDtos = map toProductDTO productRows
      productMap = Map.fromList [(p.productId, toProductDTO p) | p <- productRows]

      itemsByList :: Map.Map UUID [ShoppingListItem Result]
      itemsByList = Map.fromListWith (flip (++)) [(i.shoppingListId, [i]) | i <- itemRows]

      listDetailDtos =
        mapMaybe
          ( \lst -> do
              st <- Map.lookup lst.storeId storeMap
              let rawItems = Map.findWithDefault [] lst.shoppingListId itemsByList
                  itemDtos =
                    mapMaybe
                      (\i -> (\prod -> toItemDTO prod i) <$> Map.lookup i.productId productMap)
                      rawItems
              pure (toListDetailDTO st lst itemDtos rawItems)
          )
          listRows
