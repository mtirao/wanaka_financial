defmodule PersonalFinancial.DataCase do
  use ExUnit.CaseTemplate

  using do
    quote do
      alias PersonalFinancial.Repo

      import Ecto
      import Ecto.Changeset
      import Ecto.Query
      import PersonalFinancial.DataCase
      import PersonalFinancial.Fixtures
    end
  end

  setup tags do
    PersonalFinancial.DataCase.setup_sandbox(tags)
    PersonalFinancial.RateLimiter.clear_all()
    :ok
  end

  def setup_sandbox(tags) do
    pid = Ecto.Adapters.SQL.Sandbox.start_owner!(PersonalFinancial.Repo, shared: not tags[:async])
    on_exit(fn -> Ecto.Adapters.SQL.Sandbox.stop_owner(pid) end)
  end
end
