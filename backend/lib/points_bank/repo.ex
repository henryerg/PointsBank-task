defmodule PointsBank.Repo do
  # A boundary of its own, so contexts can depend on it while the web layer cannot.
  use Boundary, top_level?: true

  use Ecto.Repo,
    otp_app: :points_bank,
    adapter: Ecto.Adapters.Postgres

  @doc """
  Runs a function whose queries all see the database as it was at the first of them.

  Transactions that commit meanwhile are neither blocked nor visible. The function cannot
  write.
  """
  @spec snapshot((-> result)) :: result when result: term()
  def snapshot(fun) do
    # PostgreSQL sets the isolation level only at the start of a transaction.
    if in_transaction?(), do: raise("PointsBank.Repo.snapshot/1 cannot run inside a transaction")

    {:ok, result} =
      transaction(
        fn ->
          query!("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY")
          fun.()
        end,
        timeout: :infinity
      )

    result
  end
end
