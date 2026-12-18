-- | Atomic transactions and queries for the self-service account lifecycle:
-- invite-gated/open registration, single-use auth tokens (email verification,
-- password reset, account-deletion confirmation), password changes, and
-- full cascade account deletion.
module AccountRepo
  ( RegisterTxResult (..),
    registerUserTx,
    TokenConsumeResult (..),
    consumeVerificationTokenTx,
    replaceAuthTokenTx,
    resetPasswordTx,
    changePasswordTx,
    deleteAccountTx,
    -- * Invite code CLI helpers
    insertInviteCode,
    listInviteCodes,
    revokeInviteCode,
  )
where

import Data.Functor.Contravariant ((>$<))
import Data.Text (Text)
import qualified Data.Text as T
import Data.Time (UTCTime)
import Hasql.Pool (Pool, UsageError, use)
import Hasql.Session (statement)
import qualified Hasql.Transaction as Tx
import qualified Hasql.Transaction.Sessions as TxS
import Rel8
import Rel8.Expr.Text (lower)
import Prelude hiding (filter, null)

import Tables

data RegisterTxResult
  = RegisterOk (User Result)
  | RegisterEmailTaken
  | RegisterInvalidInvite

data TokenConsumeResult
  = TokenConsumed Text -- ^ userId
  | TokenInvalidOrExpired
  deriving stock (Eq, Show)

-- | Atomically validate & consume an optional invite code, create the user,
-- store an email verification token, and optionally open an initial session.
registerUserTx ::
  Maybe Text ->
  User Result ->
  AuthToken Result ->
  Maybe (Session Result) ->
  UTCTime ->
  Pool ->
  IO (Either UsageError RegisterTxResult)
registerUserTx mInviteCode userRow verifyTok mSession now pool =
  use pool . TxS.transaction TxS.ReadCommitted TxS.Write $ do
    -- 1. Check duplicate email (case-insensitive) before burning an invite use.
    existing <-
      Tx.statement () . run . select $ do
        u <- each userSchema
        where_ (lower u.username ==. lit (T.toLower userRow.username))
        pure u.userId
    case existing of
      (_ : _) -> pure RegisterEmailTaken
      [] -> do
        inviteOk <- case mInviteCode of
          Nothing -> pure True
          Just rawCode -> do
            let cleanCode = T.strip rawCode
            claimed <-
              Tx.statement () . run $
                update
                  Update
                    { target = inviteCodeSchema,
                      from = pure (),
                      set = \_ row ->
                        InviteCode
                          { code = row.code,
                            maxUses = row.maxUses,
                            usesCount = row.usesCount + lit 1,
                            expiresAt = row.expiresAt,
                            revokedAt = row.revokedAt,
                            note = row.note,
                            createdBy = row.createdBy,
                            createdAt = row.createdAt
                          },
                      updateWhere = \_ row ->
                        lower row.code ==. lit (T.toLower cleanCode)
                          &&. isNull row.revokedAt
                          &&. row.usesCount <. row.maxUses
                          &&. nullable (lit True) (>. lit now) row.expiresAt,
                      returning = Returning (.code)
                    }
            pure $ case claimed of
              (_ : _) -> True
              [] -> False
        if not inviteOk
          then pure RegisterInvalidInvite
          else do
            Tx.statement () . run_ $
              insert Insert {into = userSchema, rows = values [lit userRow], onConflict = Abort, returning = NoReturning}
            Tx.statement () . run_ $
              insert Insert {into = authTokenSchema, rows = values [lit verifyTok], onConflict = Abort, returning = NoReturning}
            case mSession of
              Just sess ->
                Tx.statement () . run_ $
                  insert Insert {into = sessionSchema, rows = values [lit sess], onConflict = Abort, returning = NoReturning}
              Nothing -> pure ()
            pure (RegisterOk userRow)

-- | Delete any previous unused tokens for @(userId, purpose)@ and insert the fresh one.
-- Also prunes expired tokens for this user.
replaceAuthTokenTx :: Text -> Text -> AuthToken Result -> UTCTime -> Pool -> IO (Either UsageError ())
replaceAuthTokenTx uid purp newTok now pool =
  use pool . TxS.transaction TxS.ReadCommitted TxS.Write $ do
    Tx.statement () . run_ $
      delete
        Delete
          { from = authTokenSchema,
            using = pure (),
            deleteWhere = \_ row ->
              row.userId ==. lit uid
                &&. ((row.purpose ==. lit purp &&. isNull row.usedAt) ||. row.expiresAt <=. lit now),
            returning = NoReturning
          }
    Tx.statement () . run_ $
      insert Insert {into = authTokenSchema, rows = values [lit newTok], onConflict = Abort, returning = NoReturning}

-- | Consume an email verification token and mark @users.email_verified_at@.
consumeVerificationTokenTx :: Text -> UTCTime -> Pool -> IO (Either UsageError TokenConsumeResult)
consumeVerificationTokenTx tokHash now pool =
  use pool . TxS.transaction TxS.ReadCommitted TxS.Write $ do
    claimed <- consumeTokenInTx tokHash "email_verification" Nothing now
    case claimed of
      [] -> pure TokenInvalidOrExpired
      (uid : _) -> do
        Tx.statement () . run_ $
          update
            Update
              { target = userSchema,
                from = pure (),
                set = \_ row ->
                  User
                    { userId = row.userId,
                      username = row.username,
                      passwordHash = row.passwordHash,
                      status = row.status,
                      emailVerifiedAt = nullable (lit (Just now)) (\_ -> row.emailVerifiedAt) row.emailVerifiedAt,
                      createdAt = row.createdAt
                    },
                updateWhere = \_ row -> row.userId ==. lit uid,
                returning = NoReturning
              }
        pure (TokenConsumed uid)

-- | Consume a password reset token, update the password hash, mark email verified,
-- and revoke all active sessions for that user.
resetPasswordTx :: Text -> Text -> UTCTime -> Pool -> IO (Either UsageError TokenConsumeResult)
resetPasswordTx tokHash newHash now pool =
  use pool . TxS.transaction TxS.ReadCommitted TxS.Write $ do
    claimed <- consumeTokenInTx tokHash "password_reset" Nothing now
    case claimed of
      [] -> pure TokenInvalidOrExpired
      (uid : _) -> do
        Tx.statement () . run_ $
          update
            Update
              { target = userSchema,
                from = pure (),
                set = \_ row ->
                  User
                    { userId = row.userId,
                      username = row.username,
                      passwordHash = lit newHash,
                      status = row.status,
                      emailVerifiedAt = nullable (lit (Just now)) (\_ -> row.emailVerifiedAt) row.emailVerifiedAt,
                      createdAt = row.createdAt
                    },
                updateWhere = \_ row -> row.userId ==. lit uid,
                returning = NoReturning
              }
        deleteAllSessionsInTx uid
        pure (TokenConsumed uid)

-- | Change a signed-in user's password and revoke all active sessions for that user.
changePasswordTx :: Text -> Text -> Pool -> IO (Either UsageError [Text])
changePasswordTx uid newHash pool =
  use pool . TxS.transaction TxS.ReadCommitted TxS.Write $ do
    updated <-
      Tx.statement () . run $
        update
          Update
            { target = userSchema,
              from = pure (),
              set = \_ row ->
                User
                  { userId = row.userId,
                    username = row.username,
                    passwordHash = lit newHash,
                    status = row.status,
                    emailVerifiedAt = row.emailVerifiedAt,
                    createdAt = row.createdAt
                  },
              updateWhere = \_ row -> row.userId ==. lit uid,
              returning = Returning (.userId)
            }
    deleteAllSessionsInTx uid
    pure updated

-- | Consume a single-use @delete_account@ confirmation token belonging to @uid@,
-- delete @shopping_lists@ first (so @ON DELETE RESTRICT@ on @stores@/@products@
-- cannot block the cascade), and delete the @users@ row (cascading all remaining
-- user tables and sessions).
deleteAccountTx :: Text -> Text -> UTCTime -> Pool -> IO (Either UsageError TokenConsumeResult)
deleteAccountTx uid tokHash now pool =
  use pool . TxS.transaction TxS.ReadCommitted TxS.Write $ do
    claimed <- consumeTokenInTx tokHash "delete_account" (Just uid) now
    case claimed of
      [] -> pure TokenInvalidOrExpired
      (_ : _) -> do
        Tx.statement () . run_ $
          delete
            Delete
              { from = shoppingListSchema,
                using = pure (),
                deleteWhere = \_ row -> row.userId ==. lit uid,
                returning = NoReturning
              }
        Tx.statement () . run_ $
          delete
            Delete
              { from = userSchema,
                using = pure (),
                deleteWhere = \_ row -> row.userId ==. lit uid,
                returning = NoReturning
              }
        pure (TokenConsumed uid)

consumeTokenInTx :: Text -> Text -> Maybe Text -> UTCTime -> Tx.Transaction [Text]
consumeTokenInTx tokHash purp mExpectedUid now =
  Tx.statement () . run $
    update
      Update
        { target = authTokenSchema,
          from = pure (),
          set = \_ row ->
            AuthToken
              { tokenHash = row.tokenHash,
                userId = row.userId,
                purpose = row.purpose,
                expiresAt = row.expiresAt,
                usedAt = lit (Just now),
                createdAt = row.createdAt
              },
          updateWhere = \_ row ->
            row.tokenHash ==. lit tokHash
              &&. row.purpose ==. lit purp
              &&. isNull row.usedAt
              &&. row.expiresAt >. lit now
              &&. maybe (lit True) (\expected -> row.userId ==. lit expected) mExpectedUid,
          returning = Returning (.userId)
        }

deleteAllSessionsInTx :: Text -> Tx.Transaction ()
deleteAllSessionsInTx uid =
  Tx.statement () . run_ $
    delete
      Delete
        { from = sessionSchema,
          using = pure (),
          deleteWhere = \_ row -> row.userId ==. lit uid,
          returning = NoReturning
        }

-- ---------------------------------------------------------- Invite code CLI

insertInviteCode :: InviteCode Result -> Pool -> IO (Either UsageError ())
insertInviteCode row pool =
  use pool . statement () . run_ $
    insert Insert {into = inviteCodeSchema, rows = values [lit row], onConflict = Abort, returning = NoReturning}

listInviteCodes :: Pool -> IO (Either UsageError [InviteCode Result])
listInviteCodes pool =
  use pool . statement () . run . select . orderBy ((.createdAt) >$< desc) $
    each inviteCodeSchema

revokeInviteCode :: Text -> UTCTime -> Pool -> IO (Either UsageError [Text])
revokeInviteCode rawCode now pool =
  use pool . statement () . run $
    update
      Update
        { target = inviteCodeSchema,
          from = pure (),
          set = \_ row ->
            InviteCode
              { code = row.code,
                maxUses = row.maxUses,
                usesCount = row.usesCount,
                expiresAt = row.expiresAt,
                revokedAt = lit (Just now),
                note = row.note,
                createdBy = row.createdBy,
                createdAt = row.createdAt
              },
          updateWhere = \_ row -> lower row.code ==. lit (T.toLower (T.strip rawCode)) &&. isNull row.revokedAt,
          returning = Returning (.code)
        }
