-- 0004_multiple_valuations_per_day.sql
-- Allow multiple valuations for the same asset on the same calendar date
-- so every re-evaluation is recorded as a new historical entry (ordered by valued_at DESC, created_at DESC).
-- Safe to run on an existing Supabase / PostgreSQL database.

ALTER TABLE valuations
    DROP CONSTRAINT IF EXISTS valuations_asset_date_key;

CREATE INDEX IF NOT EXISTS valuations_asset_date_created_idx
    ON valuations (asset_id, valued_at DESC, created_at DESC);
