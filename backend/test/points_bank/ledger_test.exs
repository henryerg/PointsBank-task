defmodule PointsBank.LedgerTest do
  use PointsBank.DataCase, async: true
  use ExUnitProperties

  alias PointsBank.Ledger
  alias PointsBank.Ledger.TopUp

  @max 9_007_199_254_740_991

  describe "top_up/2" do
    test "debits programme cash, credits the buyer and returns the new balance" do
      buyer = buyer_fixture()

      assert {:ok, %{balance_cents: 10_000}} = Ledger.top_up(buyer.id, 10_000)
      assert {:ok, %{balance_cents: 12_500} = top_up} = Ledger.top_up(buyer.id, 2_500)

      assert postings_of(top_up.id) == [
               {"buyer_prepaid", "credit", "eur_cents", 2_500},
               {"programme_cash", "debit", "eur_cents", 2_500}
             ]

      assert Ledger.prepaid_balance(buyer.id) == {:ok, 12_500}
    end

    test "affects only the buyer it is for" do
      [buyer, other] = for name <- ~w(First Second), do: buyer_fixture(name)
      {:ok, _top_up} = Ledger.top_up(buyer.id, 10_000)

      assert Ledger.prepaid_balance(other.id) == {:ok, 0}
    end

    test "rejects invalid amounts without writing anything" do
      buyer = buyer_fixture()

      for invalid <- [0, -1, 1.5, "100", nil, @max + 1] do
        assert Ledger.top_up(buyer.id, invalid) == {:error, :invalid_amount}
      end

      assert journal_count() == 0
    end

    test "rejects unknown and malformed buyer IDs" do
      for unknown <- [Ecto.UUID.generate(), "not-a-uuid", nil] do
        assert Ledger.top_up(unknown, 100) == {:error, :buyer_not_found}
        assert Ledger.prepaid_balance(unknown) == {:error, :buyer_not_found}
      end
    end

    test "rejects a balance beyond the safe maximum" do
      buyer = buyer_fixture()
      {:ok, _top_up} = Ledger.top_up(buyer.id, @max)

      assert Ledger.top_up(buyer.id, 1) == {:error, :balance_limit_exceeded}
      assert Ledger.prepaid_balance(buyer.id) == {:ok, @max}
    end
  end

  describe "post/1" do
    test "adds up a member's points from several buyers" do
      [first, second] = for name <- ~w(First Second), do: buyer_fixture(name)
      member = member_fixture()
      for buyer <- [first, second], do: {:ok, _} = Ledger.top_up(buyer.id, 1_000)

      {:ok, _journal} = post_award(first, member, 85, 100)
      {:ok, _journal} = post_award(second, member, 300, 250)

      assert Ledger.points_balance(member.id) == {:ok, 350}
      assert Ledger.prepaid_balance(first.id) == {:ok, 915}
      assert Ledger.prepaid_balance(second.id) == {:ok, 700}
    end

    test "records points even when their cost is zero cents" do
      [buyer, member] = [buyer_fixture(), member_fixture()]

      assert {:ok, journal} = post_award(buyer, member, 0, 1)

      assert postings_of(journal.id) == [
               {"member_points", "credit", "points", 1},
               {"points_issued", "debit", "points", 1}
             ]
    end

    test "rejects a journal that would make a balance negative and writes nothing" do
      [buyer, member] = [buyer_fixture(), member_fixture()]
      {:ok, _top_up} = Ledger.top_up(buyer.id, 100)

      assert post_award(buyer, member, 101, 50) == {:error, :insufficient_balance}
      assert Ledger.prepaid_balance(buyer.id) == {:ok, 100}
      assert Ledger.points_balance(member.id) == {:ok, 0}
      assert journal_count() == 1
    end

    test "is undone when the caller's transaction fails" do
      buyer = buyer_fixture()
      {:ok, _top_up} = Ledger.top_up(buyer.id, 100)

      assert Repo.transact(fn ->
               {:ok, prepaid} = Ledger.fetch_buyer_account(buyer.id)

               {:ok, journal} =
                 TopUp.journal(Ledger.programme_account(:programme_cash), prepaid, 50)

               {:ok, %{balances: balances}} = Ledger.post(journal)
               assert balances[prepaid.id] == 150
               {:error, :caller_failed}
             end) == {:error, :caller_failed}

      assert Ledger.prepaid_balance(buyer.id) == {:ok, 100}
      assert journal_count() == 1
      assert Ledger.list_balance_discrepancies() == []
    end
  end

  describe "stored balances" do
    property "always equal the balances derived from the postings, and the books close" do
      check all operations <- list_of(operation(), min_length: 1, max_length: 12), max_runs: 25 do
        buyers = for name <- ~w(First Second), do: buyer_fixture(name)
        members = for _ <- 1..2, do: member_fixture()

        for {kind, buyer, member, cents, points} <- operations do
          run(kind, Enum.at(buyers, buyer), Enum.at(members, member), cents, points)
        end

        assert Ledger.list_balance_discrepancies() == []

        totals = book_totals()

        assert totals["programme_cash"] ==
                 -(totals["buyer_prepaid"] + totals["member_obligation"])

        assert totals["points_issued"] == -totals["member_points"]
      end
    end

    test "that differ from the postings or are missing are reported and can be rebuilt" do
      [drifted, missing, correct] = for name <- ~w(First Second Third), do: buyer_fixture(name)
      for buyer <- [drifted, missing, correct], do: {:ok, _} = Ledger.top_up(buyer.id, 100)
      {:ok, drifted_account} = Ledger.fetch_buyer_account(drifted.id)
      {:ok, missing_account} = Ledger.fetch_buyer_account(missing.id)

      Repo.query!("UPDATE ledger_account_balances SET balance = 7 WHERE account_id = $1", [
        Ecto.UUID.dump!(drifted_account.id)
      ])

      Repo.query!("DELETE FROM ledger_account_balances WHERE account_id = $1", [
        Ecto.UUID.dump!(missing_account.id)
      ])

      assert Enum.sort_by(Ledger.list_balance_discrepancies(), & &1.stored) == [
               %{account: drifted_account, stored: 7, derived: 100},
               %{account: missing_account, stored: nil, derived: 100}
             ]

      assert Ledger.rebuild_balances() == :ok
      assert Ledger.list_balance_discrepancies() == []
      assert Ledger.prepaid_balance(drifted.id) == {:ok, 100}
      assert Ledger.prepaid_balance(missing.id) == {:ok, 100}
    end
  end

  test "an owner has one account of each type" do
    buyer = buyer_fixture()

    assert Ledger.open_buyer_account(buyer.id) == {:error, :account_already_open}
  end

  defp operation do
    tuple(
      {member_of([:top_up, :award, :reversal]), integer(0..1), integer(0..1), integer(0..500),
       integer(1..500)}
    )
  end

  defp run(:top_up, buyer, _member, cents, _points), do: Ledger.top_up(buyer.id, cents)

  # Rejected for an insufficient balance in many runs, which must leave no trace.
  defp run(:award, buyer, member, cents, points), do: post_award(buyer, member, cents, points)
  defp run(:reversal, buyer, member, _cents, points), do: post_reversal(buyer, member, 0, points)

  defp journal_count, do: Repo.aggregate("ledger_journals", :count)

  defp postings_of(journal_id) do
    Repo.all(
      from posting in "ledger_postings",
        join: account in "ledger_accounts",
        on: account.id == posting.account_id,
        where: posting.journal_id == type(^journal_id, :binary_id),
        order_by: account.type,
        select: {account.type, posting.direction, posting.unit, posting.amount}
    )
  end

  # Credits minus debits for each account type.
  defp book_totals do
    totals =
      Repo.all(
        from account in "ledger_accounts",
          left_join: posting in "ledger_postings",
          on: posting.account_id == account.id,
          group_by: account.type,
          select:
            {account.type,
             fragment(
               "coalesce(sum(CASE ? WHEN 'credit' THEN ? ELSE -? END), 0)::bigint",
               posting.direction,
               posting.amount,
               posting.amount
             )}
      )

    Map.new(totals)
  end
end
