defmodule EquityDashboard.Repo.Migrations.EnsureSharedWanakaTables do
  @moduledoc """
  Idempotently ensures the shared Wanaka Personal Financial tables exist so
  `equity_dashboard_phoenix` can run cleanly against both:
  - the existing shared Supabase/PostgreSQL database, and
  - fresh local/CI ExUnit test databases.

  Tracked in `equity_dashboard_schema_migrations`; `down/0` never drops
  shared tables owned by Wanaka Personal Financial.
  """
  use Ecto.Migration

  def up do
    execute """
    CREATE TABLE IF NOT EXISTS users (
        id                text        PRIMARY KEY,
        username          text        NOT NULL CHECK (length(username) BETWEEN 1 AND 120),
        password_hash     text        NOT NULL,
        status            text        NOT NULL DEFAULT 'enabled' CHECK (status IN ('enabled', 'disabled')),
        email_verified_at timestamptz,
        created_at        timestamptz NOT NULL
    )
    """

    execute "CREATE UNIQUE INDEX IF NOT EXISTS users_username_key ON users (lower(username))"

    execute """
    CREATE TABLE IF NOT EXISTS sessions (
        token_hash  text        PRIMARY KEY,
        user_id     text        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
        created_at  timestamptz NOT NULL,
        expires_at  timestamptz NOT NULL
    )
    """

    execute "CREATE INDEX IF NOT EXISTS sessions_user_id_idx ON sessions (user_id)"
    execute "CREATE INDEX IF NOT EXISTS sessions_expires_at_idx ON sessions (expires_at)"

    execute """
    CREATE TABLE IF NOT EXISTS profiles (
        user_id     text PRIMARY KEY REFERENCES users (id) ON DELETE CASCADE,
        first_name  text NOT NULL,
        last_name   text NOT NULL,
        email       text NOT NULL,
        cell_phone  text NOT NULL,
        phone       text NOT NULL,
        gender      text NOT NULL,
        address     text NOT NULL,
        city        text NOT NULL
    )
    """

    execute """
    CREATE TABLE IF NOT EXISTS preferences (
        user_id            text        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
        base_currency      text        NOT NULL CHECK (base_currency ~ '^[A-Z]{3}$'),
        equity_ai_provider text        CHECK (equity_ai_provider IS NULL OR equity_ai_provider IN ('anthropic', 'gemini', 'antigravity')),
        equity_ai_model    text        CHECK (equity_ai_model IS NULL OR length(equity_ai_model) BETWEEN 1 AND 80),
        updated_at         timestamptz NOT NULL,
        CONSTRAINT preferences_pkey PRIMARY KEY (user_id)
    )
    """

    execute """
    CREATE TABLE IF NOT EXISTS investor_profiles (
        user_id                 text           PRIMARY KEY REFERENCES users (id) ON DELETE CASCADE,
        time_horizon_years      integer        NOT NULL CHECK (time_horizon_years BETWEEN 1 AND 60),
        emergency_fund_months   integer        NOT NULL CHECK (emergency_fund_months BETWEEN 0 AND 120),
        investable_amount       numeric(20, 2) NOT NULL CHECK (investable_amount > 0),
        monthly_contribution    numeric(20, 2) NOT NULL CHECK (monthly_contribution >= 0),
        currency                text           NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
        experience_level        text           NOT NULL CHECK (experience_level IN ('beginner', 'intermediate', 'advanced')),
        max_acceptable_loss_pct integer        NOT NULL CHECK (max_acceptable_loss_pct BETWEEN 0 AND 100),
        market_drop_reaction    text           NOT NULL CHECK (market_drop_reaction IN ('sell_everything', 'sell_some', 'hold', 'buy_more')),
        esg_preference          boolean        NOT NULL,
        capacity_score          integer        NOT NULL CHECK (capacity_score BETWEEN 0 AND 100),
        tolerance_score         integer        NOT NULL CHECK (tolerance_score BETWEEN 0 AND 100),
        risk_score              integer        NOT NULL CHECK (risk_score BETWEEN 0 AND 100),
        risk_tier               text           NOT NULL CHECK (risk_tier IN ('conservative', 'moderate', 'balanced', 'growth', 'aggressive')),
        equities_pct            integer        NOT NULL CHECK (equities_pct >= 0),
        fixed_income_pct        integer        NOT NULL CHECK (fixed_income_pct >= 0),
        alternatives_pct        integer        NOT NULL CHECK (alternatives_pct >= 0),
        cash_pct                integer        NOT NULL CHECK (cash_pct >= 0),
        created_at              timestamptz    NOT NULL,
        updated_at              timestamptz    NOT NULL,
        CONSTRAINT investor_profiles_allocation_sum CHECK (equities_pct + fixed_income_pct + alternatives_pct + cash_pct = 100)
    )
    """

    execute """
    CREATE TABLE IF NOT EXISTS assets (
        id          uuid PRIMARY KEY,
        user_id     text        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
        kind        text        NOT NULL CHECK (kind IN ('asset', 'liability')),
        name        text        NOT NULL CHECK (length(name) BETWEEN 1 AND 80),
        category    text        NOT NULL,
        currency    text        NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
        notes       text,
        quantity    numeric(20, 6) CHECK (quantity IS NULL OR quantity > 0),
        created_at  timestamptz NOT NULL,
        updated_at  timestamptz NOT NULL
    )
    """

    execute "CREATE INDEX IF NOT EXISTS assets_user_id_idx ON assets (user_id)"

    execute """
    CREATE TABLE IF NOT EXISTS valuations (
        id          uuid PRIMARY KEY,
        asset_id    uuid           NOT NULL REFERENCES assets (id) ON DELETE CASCADE,
        value       numeric(20, 2) NOT NULL CHECK (value >= 0),
        valued_at   date           NOT NULL,
        note        text,
        created_at  timestamptz    NOT NULL
    )
    """

    execute "CREATE INDEX IF NOT EXISTS valuations_asset_date_created_idx ON valuations (asset_id, valued_at DESC, created_at DESC)"

    execute """
    CREATE TABLE IF NOT EXISTS fx_rate_snapshots (
        as_of       date        NOT NULL,
        source      text        NOT NULL,
        rates       jsonb       NOT NULL,
        fetched_at  timestamptz NOT NULL,
        CONSTRAINT fx_rate_snapshots_pkey PRIMARY KEY (as_of)
    )
    """
  end

  def down do
    :ok
  end
end
