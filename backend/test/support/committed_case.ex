defmodule PointsBank.CommittedCase do
  @moduledoc """
  Test case for behaviour that needs real commits or several database connections,
  such as deferred constraints and locking.

  Code inside `committed/1` runs on its own connection outside the test sandbox. The
  data it leaves behind is removed after each test, so these tests cannot be async.
  """

  use ExUnit.CaseTemplate
  use Boundary, top_level?: true, check: [in: false, out: false]

  alias Ecto.Adapters.SQL.Sandbox
  alias PointsBank.Repo

  using do
    quote do
      import PointsBank.CommittedCase
      import PointsBank.Fixtures
      import PointsBank.LedgerAssertions

      alias PointsBank.Repo
    end
  end

  setup do
    on_exit(fn -> committed(&delete_all_data/0) end)
  end

  def committed(fun), do: Sandbox.unboxed_run(Repo, fun)

  @doc "Runs the function in parallel processes, each with its own connection."
  def committed_in_parallel(inputs, fun) do
    inputs
    |> Enum.map(fn input -> Task.async(fn -> committed(fn -> fun.(input) end) end) end)
    |> Task.await_many(30_000)
  end

  defp delete_all_data do
    Repo.transact(fn ->
      # Disables the append-only triggers for this transaction only.
      Repo.query!("SET LOCAL session_replication_role = replica")

      for table <- ~w(oban_jobs reconciliations statement_notifications statements
                      idempotency_keys reversals awards ledger_postings ledger_journals
                      ledger_account_balances buyer_prices buyers members) do
        Repo.query!("DELETE FROM #{table}")
      end

      Repo.query!("DELETE FROM ledger_accounts WHERE owner_id IS NOT NULL")
      {:ok, :deleted}
    end)
  end
end
