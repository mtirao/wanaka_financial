-- 0006_fx_rate_snapshots.sql
-- Persist daily USD-anchored FX rate snapshots for historical net-worth conversion
-- and cold-start / offline resilience. Safe to run on existing databases.

CREATE TABLE IF NOT EXISTS fx_rate_snapshots (
    as_of       date        NOT NULL,
    source      text        NOT NULL,
    rates       jsonb       NOT NULL,
    fetched_at  timestamptz NOT NULL,
    CONSTRAINT fx_rate_snapshots_pkey PRIMARY KEY (as_of)
);
