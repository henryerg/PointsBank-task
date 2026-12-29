defmodule PointsBank.Ledger.JournalTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias PointsBank.Ledger.{Account, Journal, MonetaryAmount, PointsQuantity, Posting, TopUp}

  @programme_cash %Account{id: "cash", type: :programme_cash}
  @buyer_prepaid %Account{id: "prepaid", type: :buyer_prepaid, owner_id: "buyer"}
  @member_obligation %Account{id: "obligation", type: :member_obligation}
  @points_issued %Account{id: "issued", type: :points_issued}
  @member_points %Account{id: "points", type: :member_points, owner_id: "member"}

  describe "new/2" do
    test "accepts a journal that balances in EUR and in points" do
      postings = eur(@buyer_prepaid, @member_obligation, 85) ++ points(100)

      assert {:ok, %Journal{kind: :award, postings: ^postings}} = Journal.new(:award, postings)
    end

    test "accepts points postings alone, as for an award costing zero cents" do
      assert {:ok, _journal} = Journal.new(:award, points(100))
    end

    test "rejects a journal without postings" do
      assert Journal.new(:top_up, []) == {:error, :no_postings}
    end

    test "rejects an unknown kind" do
      assert Journal.new(:gift, points(100)) == {:error, :invalid_kind}
    end

    test "requires reversals, and only them, to reference a journal" do
      assert {:ok, %Journal{reverses_journal_id: "award"}} =
               Journal.new(:reversal, points(100), "award")

      assert Journal.new(:reversal, points(100)) == {:error, :invalid_reference}
      assert Journal.new(:award, points(100), "award") == {:error, :invalid_reference}
    end

    test "does not let one unit make up for the other" do
      [eur_debit, _eur_credit] = eur(@buyer_prepaid, @member_obligation, 100)
      [_points_debit, points_credit] = points(100)

      # 100 is debited and 100 is credited, but in different units.
      assert {:error, {:unbalanced, _unit}} = Journal.new(:award, [eur_debit, points_credit])
    end

    test "names the unbalanced unit" do
      [_debit, points_credit] = points(100)
      balanced_eur = eur(@buyer_prepaid, @member_obligation, 85)

      assert Journal.new(:award, [points_credit | balanced_eur]) ==
               {:error, {:unbalanced, :points}}
    end
  end

  property "any combination of transfers balances, and changing one amount breaks it" do
    check all transfers <- list_of(transfer(), min_length: 1, max_length: 10),
              postings = Enum.concat(transfers),
              index <- integer(0..(length(postings) - 1)) do
      assert {:ok, _journal} = Journal.new(:award, postings)

      tampered = List.update_at(postings, index, &increase_amount/1)
      assert {:error, {:unbalanced, _unit}} = Journal.new(:award, tampered)
    end
  end

  property "an award moves the buyer's value without changing the total owed in EUR" do
    check all cents <- integer(1..1_000_000), quantity <- integer(1..1_000_000) do
      postings = eur(@buyer_prepaid, @member_obligation, cents) ++ points(quantity)
      {:ok, journal} = Journal.new(:award, postings)

      liability_changes =
        for %{account: %{type: type}} = posting <- journal.postings,
            type in [:buyer_prepaid, :member_obligation],
            do: Posting.balance_change(posting)

      assert Enum.sum(liability_changes) == 0

      assert Journal.owned_balance_changes(journal) ==
               %{"prepaid" => -cents, "points" => quantity}
    end
  end

  describe "a top-up" do
    test "debits programme cash and credits the buyer" do
      assert {:ok, journal} = TopUp.journal(@programme_cash, @buyer_prepaid, 10_000)
      assert journal.kind == :top_up
      assert journal.postings == eur(@programme_cash, @buyer_prepaid, 10_000)
    end

    test "requires a positive integer amount" do
      for invalid <- [0, -1, 10.5, "100", nil, 9_007_199_254_740_992] do
        assert TopUp.journal(@programme_cash, @buyer_prepaid, invalid) ==
                 {:error, :invalid_amount}
      end
    end
  end

  defp transfer do
    gen all unit <- member_of([:eur, :points]), quantity <- integer(1..1_000_000) do
      case unit do
        :eur -> eur(@buyer_prepaid, @member_obligation, quantity)
        :points -> points(quantity)
      end
    end
  end

  defp eur(debited, credited, cents) do
    {:ok, postings} = Posting.transfer(debited, credited, %MonetaryAmount{cents: cents})
    postings
  end

  defp points(quantity) do
    amount = %PointsQuantity{points: quantity}
    {:ok, postings} = Posting.transfer(@points_issued, @member_points, amount)
    postings
  end

  defp increase_amount(%Posting{amount: %MonetaryAmount{cents: cents}} = posting),
    do: %{posting | amount: %MonetaryAmount{cents: cents + 1}}

  defp increase_amount(%Posting{amount: %PointsQuantity{points: points}} = posting),
    do: %{posting | amount: %PointsQuantity{points: points + 1}}
end
