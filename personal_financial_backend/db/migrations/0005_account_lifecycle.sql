-- 0005_account_lifecycle.sql
-- Self-service account lifecycle (email verification, beta invite codes, single-use auth tokens).
-- Safe to run against existing local or Supabase databases without altering already-unverified users.

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
          FROM information_schema.columns
         WHERE table_schema = current_schema()
           AND table_name = 'users'
           AND column_name = 'email_verified_at'
    ) THEN
        ALTER TABLE users ADD COLUMN email_verified_at timestamptz;
        -- Grandfather all pre-existing CLI-created users as verified so enabling
        -- email verification never locks out existing accounts.
        UPDATE users
           SET email_verified_at = created_at
         WHERE email_verified_at IS NULL;
    END IF;
END $$;

CREATE TABLE IF NOT EXISTS invite_codes (
    code        text        PRIMARY KEY CHECK (length(code) BETWEEN 4 AND 64),
    max_uses    integer     NOT NULL DEFAULT 1 CHECK (max_uses >= 1),
    uses_count  integer     NOT NULL DEFAULT 0 CHECK (uses_count >= 0 AND uses_count <= max_uses),
    expires_at  timestamptz,
    revoked_at  timestamptz,
    note        text,
    created_by  text        REFERENCES users (id) ON DELETE SET NULL,
    created_at  timestamptz NOT NULL
);

CREATE TABLE IF NOT EXISTS auth_tokens (
    token_hash  text        PRIMARY KEY,
    user_id     text        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    purpose     text        NOT NULL CHECK (purpose IN ('email_verification', 'password_reset', 'delete_account')),
    expires_at  timestamptz NOT NULL,
    used_at     timestamptz,
    created_at  timestamptz NOT NULL
);

CREATE INDEX IF NOT EXISTS auth_tokens_user_purpose_idx
    ON auth_tokens (user_id, purpose);

CREATE INDEX IF NOT EXISTS auth_tokens_expires_at_idx
    ON auth_tokens (expires_at);
