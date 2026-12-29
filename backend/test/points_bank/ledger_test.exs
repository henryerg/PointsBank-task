defmodule PointsBank.LedgerTest do
  use PointsBank.DataCase, async: true

  alias PointsBank.Ledger
  alias PointsBank.Ledger.TopUp

  @max 9_007_199_254_740_991

  describe "top_up/2" do
    test "debits programme cash, credits the buyer and returns the new balance" do
      buyer = buyer_fixture()

      assert {:ok, %{balance_cents: 10_000}} = top_up(buyer, 10_000)
      assert {:ok, %{balance_cents: 12_500} = top_up} = top_up(buyer, 2_500)

      assert postings_of(top_up.id) == [
               {"buyer_prepaid", "credit", "eur_cents", 2_500},
               {"programme_cash", "debit", "eur_cents", 2_500}
             ]

      assert Ledger.prepaid_balance(buyer.id) == {:ok, 12_500}
    end

    test "affects only the buyer it is for" do
      [buyer, other] = for name <- ~w(First Second), do: buyer_fixture(name)
      {:ok, _top_up} = top_up(buyer, 10_000)

      assert Ledger.prepaid_balance(other.id) == {:ok, 0}
    end

    test "rejects invalid amounts without writing anything" do
      buyer = buyer_fixture()

      for invalid <- [0, -1, 1.5, "100", nil, @max + 1] do
        assert top_up(buyer, invalid) == {:error, :invalid_amount}
      end

      assert journal_count() == 0
    end

    test "rejects unknown and malformed buyer IDs" do
      for unknown <- [Ecto.UUID.generate(), "not-a-uuid", nil] do
        assert Ledger.top_up(unknown, 100, unique_key()) == {:error, :buyer_not_found}
        assert Ledger.prepaid_balance(unknown) == {:error, :buyer_not_found}
      end
    end

    test "rejects a balance beyond the safe maximum" do
      buyer = buyer_fixture()
      {:ok, _top_up} = top_up(buyer, @max)

      assert top_up(buyer, 1) == {:error, :balance_limit_exceeded}
      assert Ledger.prepaid_balance(buyer.id) == {:ok, @max}
    end
  end

  describe "a repeated top-up" do
    test "with the same key and amount returns the original, whatever happened since" do
      buyer = buyer_fixture()
      {:ok, _earlier} = top_up(buyer, 1_000)
      {:ok, original} = Ledger.top_up(buyer.id, 500, "key-1")
      {:ok, _later} = top_up(buyer, 9_000)

      assert original.balance_cents == 1_500
      assert Ledger.top_up(buyer.id, 500, "key-1") == {:ok, original}
      assert Ledger.prepaid_balance(buyer.id) == {:ok, 10_500}
      assert journal_count() == 3
    end

    test "with the same key and another amount is a conflict" do
      buyer = buyer_fixture()
      {:ok, _top_up} = Ledger.top_up(buyer.id, 500, "key-1")

      assert Ledger.top_up(buyer.id, 501, "key-1") == {:error, :idempotency_conflict}
      assert Ledger.prepaid_balance(buyer.id) == {:ok, 500}
    end
  end

  describe "post/3" do
    test "adds up a member's points from several buyers" do
      [first, second] = for name <- ~w(First Second), do: buyer_fixture(name)
      member = member_fixture()
      for buyer <- [first, second], do: {:ok, _} = top_up(buyer, 1_000)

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
      {:ok, _top_up} = top_up(buyer, 100)

      assert post_award(buyer, member, 101, 50) == {:error, :insufficient_balance}
      assert Ledger.prepaid_balance(buyer.id) == {:ok, 100}
      assert Ledger.points_balance(member.id) == {:ok, 0}
      assert journal_count() == 1
    end

    test "is undone when the caller's transaction fails" do
      buyer = buyer_fixture()
      {:ok, _top_up} = top_up(buyer, 100)

      assert Repo.transact(fn ->
               {:ok, prepaid} = Ledger.fetch_buyer_account(buyer.id)

               {:ok, journal} =
                 TopUp.journal(Ledger.programme_account(:programme_cash), prepaid, 50)

               locked = Ledger.lock_accounts([prepaid])
               {:ok, %{balances: balances}} = Ledger.post(journal, locked)
               assert balances[prepaid.id] == 150
               {:error, :caller_failed}
             end) == {:error, :caller_failed}

      assert Ledger.prepaid_balance(buyer.id) == {:ok, 100}
      assert journal_count() == 1
      assert Ledger.list_balance_discrepancies() == []
    end
  end

  describe "stored balances" do
    test "that differ from the postings or are missing are reported and can be rebuilt" do
      [drifted, missing, correct] = for name <- ~w(First Second Third), do: buyer_fixture(name)
      for buyer <- [drifted, missing, correct], do: {:ok, _} = top_up(buyer, 100)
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
end
