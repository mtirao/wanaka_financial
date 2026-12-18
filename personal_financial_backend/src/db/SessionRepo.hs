-- | Server-side sessions, keyed by the SHA-256 of the cookie token.
module SessionRepo
  ( insertSession,
    findActiveSession,
    deleteSession,
    deleteUserSessions,
    deleteExpiredSessions,
  )
where

import Data.Text (Text)
import Data.Time (UTCTime)
import Hasql.Pool (Pool, UsageError, use)
import Hasql.Session (statement)
import Rel8
import Prelude hiding (filter, null)

import Tables

insertSession :: Session Result -> Pool -> IO (Either UsageError ())
insertSession row pool =
  use pool . statement () . run_ $
    insert Insert {into = sessionSchema, rows = values [lit row], onConflict = Abort, returning = NoReturning}

-- | The session with this token hash, if it hasn't expired, and its (enabled) user.
findActiveSession :: Text -> UTCTime -> Pool -> IO (Either UsageError [(Session Result, User Result)])
findActiveSession hash now pool =
  use pool . statement () . run . select $ do
    s <- each sessionSchema
    where_ (s.tokenHash ==. lit hash &&. s.expiresAt >. lit now)
    u <- each userSchema
    where_ (u.userId ==. s.userId &&. u.status ==. lit "enabled")
    pure (s, u)

deleteSession :: Text -> Pool -> IO (Either UsageError ())
deleteSession hash pool =
  use pool . statement () . run_ $
    delete
      Delete
        { from = sessionSchema,
          using = pure (),
          deleteWhere = \_ row -> row.tokenHash ==. lit hash,
          returning = NoReturning
        }

-- | Revoke every active session for @uid@ ("Sign out everywhere", password change/reset).
deleteUserSessions :: Text -> Pool -> IO (Either UsageError ())
deleteUserSessions uid pool =
  use pool . statement () . run_ $
    delete
      Delete
        { from = sessionSchema,
          using = pure (),
          deleteWhere = \_ row -> row.userId ==. lit uid,
          returning = NoReturning
        }

-- | Housekeeping, run on every sign-in.
deleteExpiredSessions :: UTCTime -> Pool -> IO (Either UsageError ())
deleteExpiredSessions now pool =
  use pool . statement () . run_ $
    delete
      Delete
        { from = sessionSchema,
          using = pure (),
          deleteWhere = \_ row -> row.expiresAt <=. lit now,
          returning = NoReturning
        }
