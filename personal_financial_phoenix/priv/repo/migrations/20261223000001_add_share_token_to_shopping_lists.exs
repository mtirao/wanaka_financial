defmodule PersonalFinancial.Repo.Migrations.AddShareTokenToShoppingLists do
  use Ecto.Migration

  def up do
    execute """
    ALTER TABLE shopping_lists
      ADD COLUMN IF NOT EXISTS share_token TEXT,
      ADD COLUMN IF NOT EXISTS shared_at TIMESTAMPTZ
    """

    execute """
    CREATE UNIQUE INDEX IF NOT EXISTS shopping_lists_share_token_unique
      ON shopping_lists (share_token)
      WHERE share_token IS NOT NULL
    """
  end

  def down do
    execute "DROP INDEX IF EXISTS shopping_lists_share_token_unique"

    execute """
    ALTER TABLE shopping_lists
      DROP COLUMN IF EXISTS shared_at,
      DROP COLUMN IF EXISTS share_token
    """
  end
end
