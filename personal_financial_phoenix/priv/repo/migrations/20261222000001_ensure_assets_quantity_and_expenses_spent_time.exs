defmodule PersonalFinancial.Repo.Migrations.EnsureAssetsQuantityAndExpensesSpentTime do
  @moduledoc """
  Ensures `assets.quantity` and `expenses.spent_time` exist on older local
  databases created before those columns were introduced, where the baseline
  `CREATE TABLE IF NOT EXISTS` skipped adding new columns to existing tables.
  """
  use Ecto.Migration

  def up do
    execute """
    ALTER TABLE assets
        ADD COLUMN IF NOT EXISTS quantity numeric(20, 6)
        CHECK (quantity IS NULL OR quantity > 0)
    """

    execute """
    ALTER TABLE expenses
        ADD COLUMN IF NOT EXISTS spent_time text
        CHECK (spent_time IS NULL OR spent_time ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$')
    """
  end

  def down do
    :ok
  end
end
