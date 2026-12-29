defmodule PointsBank.Reporting.ConcurrencyTest do
  @moduledoc """
  Statements and reconciliation while other connections commit financial transactions.
  """

  use PointsBank.CommittedCase, async: false

  alias PointsBank.{Ledger, Reporting}

  @from "2026-01-01"
  @to "2026-02-01"

  test "simultaneous finalizations create one statement and one notification" do
    buyer = committed(fn -> funded_buyer_fixture("0.01", 100) end)

    results =
      committed_in_parallel(1..10, fn _ -> Reporting.finalize_statement(buyer.id, @from, @to) end)

    outcomes = Enum.frequencies_by(results, fn {:ok, {outcome, _statement}} -> outcome end)
    assert outcomes == %{finalized: 1, already_finalized: 9}
    assert [_one] = Enum.uniq_by(results, fn {:ok, {_outcome, statement}} -> statement end)

    for table <- ~w(statements statement_notifications oban_jobs) do
      assert committed(fn -> Repo.aggregate(table, :count) end) == 1
    end
  end

  # The journal is dated inside the period but commits only after the statement is
  # requested. Without waiting for it, the statement would be permanently wrong.
  for operation <- [:finalize, :read] do
    test "#{operation}: a statement waits for a journal of its period that is not committed yet" do
      buyer = committed(&buyer_fixture/0)
      test = self()

      writer =
        Task.async(fn ->
          committed(fn ->
            Repo.transact(fn ->
              post_top_up(buyer, 70, ~U[2026-01-31 23:59:59.000000Z])
              send(test, :posted)
              receive do: (:commit -> {:ok, :committed})
            end)
          end)
        end)

      assert_receive :posted, 5_000
      reader = Task.async(fn -> committed(fn -> request(unquote(operation), buyer) end) end)
      refute Task.yield(reader, 200)

      send(writer.pid, :commit)
      assert Task.await(writer) == {:ok, :committed}
      assert Task.await(reader).totals.closing_balance_cents == 70
    end
  end

  test "a failure after the statement was stored leaves neither statement nor job" do
    buyer = committed(fn -> funded_buyer_fixture("0.01", 100) end)

    committed(fn ->
      Repo.query!("ALTER TABLE oban_jobs ADD CONSTRAINT no_jobs CHECK (false) NOT VALID")
    end)

    on_exit(fn ->
      committed(fn -> Repo.query!("ALTER TABLE oban_jobs DROP CONSTRAINT no_jobs") end)
    end)

    assert_raise Ecto.ConstraintError, ~r/no_jobs/, fn ->
      committed(fn -> Reporting.finalize_statement(buyer.id, @from, @to) end)
    end

    for table <- ~w(statements statement_notifications oban_jobs) do
      assert committed(fn -> Repo.aggregate(table, :count) end) == 0
    end

    assert committed(fn ->
             Repo.query!(
               "SELECT count(*) FROM ledger_account_balances WHERE closed_until IS NOT NULL"
             ).rows
           end) == [[0]]
  end

  test "statements read during awards and reversals always add up" do
    {buyer, member} =
      committed(fn -> {funded_buyer_fixture("0.0085", 100_000), member_fixture()} end)

    today = Date.utc_today()

    results =
      committed_in_parallel(1..40, fn
        n when rem(n, 2) == 0 ->
          award = award_fixture(buyer, member, 101)
          {:ok, _} = reverse(award, 50)
          :written

        _n ->
          {:ok, statement} =
            Reporting.read_statement(buyer.id, Date.add(today, -1), Date.add(today, 2))

          statement.status
      end)

    assert Enum.frequencies(results) == %{written: 20, open: 20}
  end

  test "reconciliation reports no drift while balances are changing" do
    {buyer, member} =
      committed(fn -> {funded_buyer_fixture("0.01", 100_000), member_fixture()} end)

    results =
      committed_in_parallel(1..30, fn
        n when rem(n, 5) == 0 ->
          Reporting.reconcile().discrepancies

        _n ->
          for _ <- 1..5, do: {:ok, _} = award(buyer, member, 10)
          []
      end)

    assert Enum.all?(results, &(&1 == []))
  end

  test "all checks of a reconciliation read the same snapshot" do
    buyer = committed(fn -> funded_buyer_fixture("0.01", 100) end)

    counts =
      committed(fn ->
        Repo.snapshot(fn ->
          before = Repo.aggregate("ledger_journals", :count)
          Task.await(Task.async(fn -> committed(fn -> {:ok, _} = top_up(buyer, 5) end) end))
          {before, Repo.aggregate("ledger_journals", :count)}
        end)
      end)

    assert counts == {1, 1}
    assert committed(fn -> Repo.aggregate("ledger_journals", :count) end) == 2
  end

  defp request(:read, buyer) do
    {:ok, statement} = Reporting.read_statement(buyer.id, @from, @to)
    statement
  end

  defp request(:finalize, buyer) do
    {:ok, {:finalized, statement}} = Reporting.finalize_statement(buyer.id, @from, @to)
    statement
  end

  defp post_top_up(buyer, cents, at) do
    {:ok, account} = Ledger.fetch_buyer_account(buyer.id)
    cash = Ledger.programme_account(:programme_cash)
    {:ok, journal} = Ledger.TopUp.journal(cash, account, cents)
    {:ok, _} = Ledger.post(journal, %{Ledger.lock_accounts([account]) | locked_at: at})
  end
end
