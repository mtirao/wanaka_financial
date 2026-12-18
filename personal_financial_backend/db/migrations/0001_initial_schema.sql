-- 0001_initial_schema.sql
-- Baseline schema for wanaka_personal_financial (core auth, profile, assets/debts,
-- valuations, expenses, preferences, investor profile, and shopping tracker).
-- Every user-owned row references users (id); deleting a user deletes their data.
-- Safe to run on existing databases (all objects use IF NOT EXISTS).

CREATE TABLE IF NOT EXISTS users (
    id                text        PRIMARY KEY,
    username          text        NOT NULL CHECK (length(username) BETWEEN 1 AND 120),
    password_hash     text        NOT NULL,              -- bcrypt ($2a$/$2b$)
    status            text        NOT NULL DEFAULT 'enabled' CHECK (status IN ('enabled', 'disabled')),
    created_at        timestamptz NOT NULL
);
CREATE UNIQUE INDEX IF NOT EXISTS users_username_key ON users (lower(username));

CREATE TABLE IF NOT EXISTS sessions (
    token_hash  text        PRIMARY KEY,
    user_id     text        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    created_at  timestamptz NOT NULL,
    expires_at  timestamptz NOT NULL
);
CREATE INDEX IF NOT EXISTS sessions_user_id_idx ON sessions (user_id);
CREATE INDEX IF NOT EXISTS sessions_expires_at_idx ON sessions (expires_at);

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
);

CREATE TABLE IF NOT EXISTS assets (
    id          uuid        PRIMARY KEY,
    user_id     text        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    kind        text        NOT NULL CHECK (kind IN ('asset', 'liability')),
    name        text        NOT NULL CHECK (length(name) BETWEEN 1 AND 80),
    category    text        NOT NULL,
    currency    text        NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    notes       text,
    created_at  timestamptz NOT NULL,
    updated_at  timestamptz NOT NULL
);
CREATE INDEX IF NOT EXISTS assets_user_id_idx ON assets (user_id);

CREATE TABLE IF NOT EXISTS valuations (
    id          uuid           PRIMARY KEY,
    asset_id    uuid           NOT NULL REFERENCES assets (id) ON DELETE CASCADE,
    value       numeric(20, 2) NOT NULL CHECK (value >= 0),
    valued_at   date           NOT NULL,
    note        text,
    created_at  timestamptz    NOT NULL,
    CONSTRAINT valuations_asset_date_key UNIQUE (asset_id, valued_at)
);

CREATE TABLE IF NOT EXISTS expenses (
    id          uuid           PRIMARY KEY,
    user_id     text           NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    date        date           NOT NULL,
    amount      numeric(20, 2) NOT NULL CHECK (amount > 0),
    currency    text           NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    category    text           NOT NULL,
    description text,
    created_at  timestamptz    NOT NULL,
    updated_at  timestamptz    NOT NULL
);
CREATE INDEX IF NOT EXISTS expenses_user_date_idx ON expenses (user_id, date DESC);

CREATE TABLE IF NOT EXISTS preferences (
    user_id       text        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    base_currency text        NOT NULL CHECK (base_currency ~ '^[A-Z]{3}$'),
    updated_at    timestamptz NOT NULL,
    CONSTRAINT preferences_pkey PRIMARY KEY (user_id)
);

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
);

CREATE TABLE IF NOT EXISTS stores (
    id          uuid             PRIMARY KEY,
    user_id     text             NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    name        text             NOT NULL CHECK (length(name) BETWEEN 1 AND 80),
    address     text,
    latitude    double precision CHECK (latitude BETWEEN -90 AND 90),
    longitude   double precision CHECK (longitude BETWEEN -180 AND 180),
    created_at  timestamptz      NOT NULL,
    updated_at  timestamptz      NOT NULL,
    CONSTRAINT stores_coords_pair CHECK ((latitude IS NULL) = (longitude IS NULL))
);
CREATE INDEX IF NOT EXISTS stores_user_id_idx ON stores (user_id);

CREATE TABLE IF NOT EXISTS products (
    id            uuid        PRIMARY KEY,
    user_id       text        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    name          text        NOT NULL CHECK (length(name) BETWEEN 1 AND 120),
    brand         text,
    presentation  text,
    default_unit  text        NOT NULL DEFAULT 'unit'
                              CHECK (default_unit IN ('unit', 'kg', 'g', 'lb', 'oz')),
    created_at    timestamptz NOT NULL,
    updated_at    timestamptz NOT NULL
);
CREATE INDEX IF NOT EXISTS products_user_id_idx ON products (user_id);
CREATE UNIQUE INDEX IF NOT EXISTS products_user_identity_key
    ON products (user_id, lower(name), lower(coalesce(brand, '')), lower(coalesce(presentation, '')));

CREATE TABLE IF NOT EXISTS shopping_lists (
    id             uuid        PRIMARY KEY,
    user_id        text        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    store_id       uuid        NOT NULL REFERENCES stores (id) ON DELETE RESTRICT,
    title          text,
    shopping_date  date        NOT NULL,
    currency       text        NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    category       text        NOT NULL DEFAULT 'groceries',
    status         text        NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'completed')),
    expense_id     uuid        REFERENCES expenses (id) ON DELETE SET NULL,
    notes          text,
    created_at     timestamptz NOT NULL,
    updated_at     timestamptz NOT NULL,
    completed_at   timestamptz
);
CREATE INDEX IF NOT EXISTS shopping_lists_user_date_idx
    ON shopping_lists (user_id, shopping_date DESC, created_at DESC);
CREATE INDEX IF NOT EXISTS shopping_lists_store_idx ON shopping_lists (store_id);
CREATE UNIQUE INDEX IF NOT EXISTS shopping_lists_expense_id_key
    ON shopping_lists (expense_id) WHERE expense_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS shopping_list_items (
    id                uuid           PRIMARY KEY,
    shopping_list_id  uuid           NOT NULL REFERENCES shopping_lists (id) ON DELETE CASCADE,
    product_id        uuid           NOT NULL REFERENCES products (id) ON DELETE RESTRICT,
    unit              text           NOT NULL CHECK (unit IN ('unit', 'kg', 'g', 'lb', 'oz')),
    quantity          numeric(14, 3) NOT NULL CHECK (quantity > 0),
    unit_price        numeric(20, 4) CHECK (unit_price >= 0),
    total_price       numeric(20, 2) CHECK (total_price >= 0),
    purchased         boolean        NOT NULL DEFAULT false,
    notes             text,
    position          integer        NOT NULL DEFAULT 0,
    created_at        timestamptz    NOT NULL,
    updated_at        timestamptz    NOT NULL
);
CREATE INDEX IF NOT EXISTS shopping_list_items_list_idx
    ON shopping_list_items (shopping_list_id, position, created_at);
CREATE INDEX IF NOT EXISTS shopping_list_items_product_idx
    ON shopping_list_items (product_id);
