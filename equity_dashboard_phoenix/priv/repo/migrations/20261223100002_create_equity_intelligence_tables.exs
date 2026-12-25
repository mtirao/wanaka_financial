defmodule EquityDashboard.Repo.Migrations.CreateEquityIntelligenceTables do
  @moduledoc """
  Creates the additive tables owned by Wanaka Equity Intelligence:
  - `equity_trades`: Buy/sell ledger for cost basis, P&L, and trade journal
  - `equity_watchlist_items`: Candidate tickers with target buy/sell prices
  - `equity_research_reports`: Persisted multi-tool AI research memos
  """
  use Ecto.Migration

  def up do
    execute """
    CREATE TABLE IF NOT EXISTS equity_trades (
        id          uuid           PRIMARY KEY,
        user_id     text           NOT NULL REFERENCES users (id) ON DELETE CASCADE,
        asset_id    uuid           REFERENCES assets (id) ON DELETE SET NULL,
        ticker      text           NOT NULL CHECK (length(ticker) BETWEEN 1 AND 32),
        side        text           NOT NULL CHECK (side IN ('buy', 'sell')),
        quantity    numeric(20, 6) NOT NULL CHECK (quantity > 0),
        price       numeric(20, 4) NOT NULL CHECK (price >= 0),
        fees        numeric(20, 2) NOT NULL DEFAULT 0 CHECK (fees >= 0),
        currency    text           NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
        executed_at date           NOT NULL,
        thesis_note text,
        report_id   uuid,
        created_at  timestamptz    NOT NULL
    )
    """

    execute """
    CREATE INDEX IF NOT EXISTS equity_trades_user_ticker_idx
        ON equity_trades (user_id, upper(ticker), executed_at DESC, created_at DESC)
    """

    execute """
    CREATE TABLE IF NOT EXISTS equity_watchlist_items (
        id                uuid           PRIMARY KEY,
        user_id           text           NOT NULL REFERENCES users (id) ON DELETE CASCADE,
        ticker            text           NOT NULL CHECK (length(ticker) BETWEEN 1 AND 32),
        company_name      text,
        exchange          text,
        currency          text           NOT NULL DEFAULT 'USD' CHECK (currency ~ '^[A-Z]{3}$'),
        target_buy_price  numeric(20, 4) CHECK (target_buy_price IS NULL OR target_buy_price >= 0),
        target_sell_price numeric(20, 4) CHECK (target_sell_price IS NULL OR target_sell_price >= 0),
        notes             text,
        created_at        timestamptz    NOT NULL,
        updated_at        timestamptz    NOT NULL
    )
    """

    execute """
    CREATE UNIQUE INDEX IF NOT EXISTS equity_watchlist_user_ticker_unique
        ON equity_watchlist_items (user_id, upper(ticker))
    """

    execute """
    CREATE TABLE IF NOT EXISTS equity_research_reports (
        id              uuid           PRIMARY KEY,
        user_id         text           NOT NULL REFERENCES users (id) ON DELETE CASCADE,
        ticker          text           NOT NULL CHECK (length(ticker) BETWEEN 1 AND 32),
        company_name    text,
        provider        text           NOT NULL CHECK (provider IN ('anthropic', 'gemini', 'antigravity')),
        model           text           NOT NULL,
        action          text           NOT NULL CHECK (action IN ('strong_buy', 'buy', 'hold', 'trim', 'sell')),
        conviction      text           NOT NULL CHECK (conviction IN ('high', 'medium', 'low')),
        current_price   numeric(20, 4),
        fair_value_low  numeric(20, 4),
        fair_value_high numeric(20, 4),
        currency        text,
        summary         text           NOT NULL,
        report_json     jsonb          NOT NULL,
        created_at      timestamptz    NOT NULL
    )
    """

    execute """
    CREATE INDEX IF NOT EXISTS equity_research_reports_user_ticker_idx
        ON equity_research_reports (user_id, upper(ticker), created_at DESC)
    """
  end

  def down do
    execute "DROP TABLE IF EXISTS equity_research_reports"
    execute "DROP TABLE IF EXISTS equity_watchlist_items"
    execute "DROP TABLE IF EXISTS equity_trades"
  end
end
