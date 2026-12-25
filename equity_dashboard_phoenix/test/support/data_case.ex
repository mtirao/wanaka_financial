defmodule EquityDashboard.DataCase do
  use ExUnit.CaseTemplate

  using do
    quote do
      alias EquityDashboard.Repo
      import Ecto
      import Ecto.Query
      import EquityDashboard.Fixtures
    end
  end

  setup tags do
    pid = Ecto.Adapters.SQL.Sandbox.start_owner!(EquityDashboard.Repo, shared: not tags[:async])
    on_exit(fn -> Ecto.Adapters.SQL.Sandbox.stop_owner(pid) end)
    :ok
  end
end
