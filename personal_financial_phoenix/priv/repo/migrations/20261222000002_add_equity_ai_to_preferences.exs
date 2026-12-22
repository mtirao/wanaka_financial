defmodule PersonalFinancial.Repo.Migrations.AddEquityAiToPreferences do
  @moduledoc """
  Adds per-user `equity_ai_provider` (`anthropic` | `gemini` | `antigravity`)
  and optional `equity_ai_model` override to `preferences`.
  """
  use Ecto.Migration

  def up do
    execute """
    ALTER TABLE preferences
        ADD COLUMN IF NOT EXISTS equity_ai_provider text
        CHECK (equity_ai_provider IS NULL OR equity_ai_provider IN ('anthropic', 'gemini', 'antigravity'))
    """

    execute """
    ALTER TABLE preferences
        ADD COLUMN IF NOT EXISTS equity_ai_model text
        CHECK (equity_ai_model IS NULL OR length(equity_ai_model) BETWEEN 1 AND 80)
    """
  end

  def down do
    :ok
  end
end
