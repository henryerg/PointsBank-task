defmodule PointsBank.DataCase do
  @moduledoc """
  Test case for code that uses the database. Each test runs in a rolled-back
  transaction, so it is not suitable for proving behaviour across connections.
  """

  use ExUnit.CaseTemplate
  use Boundary, top_level?: true, check: [in: false, out: false]

  using do
    quote do
      alias PointsBank.Repo

      import Ecto.Query
      import PointsBank.Fixtures
      import PointsBank.LedgerAssertions
    end
  end

  setup tags do
    setup_sandbox(tags)
    :ok
  end

  def setup_sandbox(tags) do
    pid = Ecto.Adapters.SQL.Sandbox.start_owner!(PointsBank.Repo, shared: not tags[:async])
    on_exit(fn -> Ecto.Adapters.SQL.Sandbox.stop_owner(pid) end)
  end
end
