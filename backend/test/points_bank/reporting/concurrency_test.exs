defmodule PointsBank.Reporting.ConcurrencyTest do
  @moduledoc """
  Statements and reconciliation while other connections commit financial transactions.
  """

  use PointsBank.CommittedCase, async: false

  alias PointsBank.{Ledger, Reporting}

  @from "2026-01-01"
  @to "2026-02-01"

  # The journal is dated inside the period but commits only after the statement is
  # requested. Without waiting for it, a later read would give a different answer.
  test "a statement waits for a journal of its period that is not committed yet" do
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
    reader = Task.async(fn -> committed(fn -> read_january(buyer) end) end)
    refute Task.yield(reader, 200)

    send(writer.pid, :commit)
    assert Task.await(writer) == {:ok, :committed}
    assert Task.await(reader).totals.closing_balance_cents == 70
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

  defp read_january(buyer) do
    {:ok, statement} = Reporting.read_statement(buyer.id, @from, @to)
    statement
  end

  defp post_top_up(buyer, cents, at) do
    {:ok, account} = Ledger.fetch_buyer_account(buyer.id)
    cash = Ledger.programme_account(:programme_cash)
    {:ok, journal} = Ledger.TopUp.journal(cash, account, cents)
    {:ok, _} = Ledger.post(journal, %{Ledger.lock_accounts([account]) | locked_at: at})
  end
end
