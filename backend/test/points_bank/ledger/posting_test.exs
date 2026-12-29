defmodule PointsBank.Ledger.PostingTest do
  use ExUnit.Case, async: true

  alias PointsBank.Ledger.{Account, MonetaryAmount, PointsQuantity, Posting}

  @programme_cash %Account{id: "cash", type: :programme_cash}
  @buyer_prepaid %Account{id: "prepaid", type: :buyer_prepaid, owner_id: "buyer"}
  @member_points %Account{id: "points", type: :member_points, owner_id: "member"}
  @max 9_007_199_254_740_991

  describe "amounts" do
    test "accept the whole safe integer range" do
      assert {:ok, %MonetaryAmount{cents: 0}} = MonetaryAmount.new(0)
      assert {:ok, %MonetaryAmount{cents: @max}} = MonetaryAmount.new(@max)
      assert {:ok, %PointsQuantity{points: 1}} = PointsQuantity.new(1)
      assert {:ok, %PointsQuantity{points: @max}} = PointsQuantity.new(@max)
    end

    test "reject anything else" do
      for invalid <- [-1, @max + 1, 1.0, "1", nil, Decimal.new(1)] do
        assert MonetaryAmount.new(invalid) == {:error, :invalid_amount}
        assert PointsQuantity.new(invalid) == {:error, :invalid_points}
      end
    end

    test "zero points are not a quantity" do
      assert PointsQuantity.new(0) == {:error, :invalid_points}
    end
  end

  describe "new/3" do
    test "accepts an amount in the unit of the account" do
      assert {:ok, posting} = Posting.new(@buyer_prepaid, :credit, %MonetaryAmount{cents: 5})
      assert Posting.unit(posting) == :eur_cents
      assert Posting.quantity(posting) == 5
    end

    test "rejects an unknown direction" do
      assert Posting.new(@buyer_prepaid, :sideways, %MonetaryAmount{cents: 5}) ==
               {:error, :invalid_direction}
    end

    test "rejects an amount in another unit" do
      assert Posting.new(@buyer_prepaid, :credit, %PointsQuantity{points: 5}) ==
               {:error, :unit_mismatch}

      assert Posting.new(@member_points, :credit, %MonetaryAmount{cents: 5}) ==
               {:error, :unit_mismatch}
    end

    test "rejects zero, negative and untyped amounts" do
      for invalid <- [%MonetaryAmount{cents: 0}, %MonetaryAmount{cents: -5}, 5] do
        assert Posting.new(@buyer_prepaid, :credit, invalid) == {:error, :invalid_amount}
      end
    end
  end

  describe "transfer/3" do
    test "debits the first account and credits the second" do
      assert {:ok, [debit, credit]} =
               Posting.transfer(@programme_cash, @buyer_prepaid, %MonetaryAmount{cents: 5})

      assert {debit.account, debit.direction} == {@programme_cash, :debit}
      assert {credit.account, credit.direction} == {@buyer_prepaid, :credit}
    end

    test "produces nothing for zero cents" do
      assert Posting.transfer(@programme_cash, @buyer_prepaid, %MonetaryAmount{cents: 0}) ==
               {:ok, []}
    end

    test "rejects accounts with different units" do
      assert Posting.transfer(@programme_cash, @member_points, %MonetaryAmount{cents: 5}) ==
               {:error, :unit_mismatch}
    end
  end

  test "the normal side of the account decides whether a posting increases its balance" do
    amount = %MonetaryAmount{cents: 5}

    changes =
      for account <- [@programme_cash, @buyer_prepaid], direction <- [:debit, :credit] do
        {:ok, posting} = Posting.new(account, direction, amount)
        Posting.balance_change(posting)
      end

    assert changes == [5, -5, -5, 5]
  end

  test "a balance stays between zero and the safe maximum" do
    assert Account.change_balance(5, -5) == {:ok, 0}
    assert Account.change_balance(5, -6) == {:error, :insufficient_balance}
    assert Account.change_balance(@max - 1, 1) == {:ok, @max}
    assert Account.change_balance(@max, 1) == {:error, :balance_limit_exceeded}
  end
end
