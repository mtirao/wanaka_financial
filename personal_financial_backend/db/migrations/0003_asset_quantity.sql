-- 0003_asset_quantity.sql
-- Additive migration to store how many shares/units the user holds for equity assets.
-- Safe to run on an existing Supabase / PostgreSQL database.

ALTER TABLE assets
    ADD COLUMN IF NOT EXISTS quantity numeric(20, 6)
    CHECK (quantity IS NULL OR quantity > 0);
