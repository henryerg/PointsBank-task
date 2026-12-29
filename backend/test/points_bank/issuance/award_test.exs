defmodule PointsBank.Issuance.AwardTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias PointsBank.Issuance.{Award, Exchange, RefundAllocation, Reversal}
  alias PointsBank.Ledger.{Account, MonetaryAmount, PointsQuantity, Posting}

  describe "check_funds/2" do
    test "accepts a cost up to the whole balance" do
      assert Award.check_funds(%MonetaryAmount{cents: 100}, 100) == :ok
      assert Award.check_funds(%MonetaryAmount{cents: 0}, 0) == :ok
    end

    test "reports what is missing" do
      assert Award.check_funds(%MonetaryAmount{cents: 101}, 100) ==
               {:error, {:insufficient_balance, %{required_cents: 101, available_cents: 100}}}
    end
  end

  describe "refund/2" do
    test "of the whole award is its original cost" do
      assert refund(award(points: 3, cost_cents: 100), 3) == 100
    end

    test "is allocated cumulatively, so rounding does not add up" do
      # 33.33, 66.67 and 100 cents in total
      assert refunds(award(points: 3, cost_cents: 100), [1, 1, 1]) == [33, 34, 33]
    end

    test "rounds cumulative ties to the even cent" do
      # 0.5, 1, 1.5 and 2 cents in total
      assert refunds(award(points: 4, cost_cents: 2), [1, 1, 1, 1]) == [0, 1, 1, 0]
    end

    test "can be zero cents" do
      assert refund(award(points: 1_000, cost_cents: 1), 1) == 0
      assert refund(award(points: 10, cost_cents: 0), 10) == 0
    end

    test "is rejected for more points than remain" do
      award = award(points: 10, cost_cents: 100)
      assert exceeds?(award, 11, 10)

      partly = reversed(award, 4)
      assert exceeds?(partly, 7, 6)
      assert refund(partly, 6) == 60

      assert partly |> reversed(6) |> exceeds?(1, 0)
    end

    test "is exact at the largest supported amounts" do
      max = 9_007_199_254_740_991
      award = award(points: max, cost_cents: max)

      assert refund(award, max) == max
      assert refund(award, max - 1) == max - 1
      assert award |> reversed(1) |> refund(max - 1) == max - 1
    end
  end

  property "any sequence of partial reversals refunds exactly the original cost" do
    check all parts <- list_of(integer(1..1_000), min_length: 1, max_length: 30),
              cost_cents <- integer(0..100_000) do
      refunds = refunds(award(points: Enum.sum(parts), cost_cents: cost_cents), parts)

      assert Enum.sum(refunds) == cost_cents
      assert Enum.all?(refunds, &(&1 >= 0))
    end
  end

  property "the total refunded is never a cent away from its exact share" do
    check all points <- integer(1..1_000_000),
              reversed <- integer(0..points),
              cost_cents <- integer(0..1_000_000) do
      cumulative = RefundAllocation.cumulative_cents(cost_cents, points, reversed)

      assert 2 * abs(cumulative * points - cost_cents * reversed) <= points
    end
  end

  describe "journals" do
    @accounts %Exchange{
      buyer_prepaid: %Account{id: "prepaid", type: :buyer_prepaid, owner_id: "buyer"},
      member_obligation: %Account{id: "obligation", type: :member_obligation},
      points_issued: %Account{id: "issued", type: :points_issued},
      member_points: %Account{id: "points", type: :member_points, owner_id: "member"}
    }

    test "an award moves value from the buyer to the member" do
      assert changes(award_journal(85, 100)) ==
               %{"prepaid" => -85, "obligation" => 85, "issued" => 100, "points" => 100}
    end

    test "a reversal mirrors the award and references its journal" do
      {:ok, journal} =
        Exchange.reversal_journal(
          @accounts,
          %MonetaryAmount{cents: 85},
          %PointsQuantity{points: 100},
          "award-journal"
        )

      assert journal.reverses_journal_id == "award-journal"

      assert changes(journal) ==
               %{"prepaid" => 85, "obligation" => -85, "issued" => -100, "points" => -100}
    end

    test "zero cents leave only the points postings" do
      assert changes(award_journal(0, 1)) == %{"issued" => 1, "points" => 1}
    end

    defp award_journal(cents, points) do
      {:ok, journal} =
        Exchange.award_journal(
          @accounts,
          %MonetaryAmount{cents: cents},
          %PointsQuantity{points: points}
        )

      journal
    end

    defp changes(journal),
      do: Map.new(journal.postings, &{&1.account.id, Posting.balance_change(&1)})
  end

  defp award(attributes) do
    struct!(
      %Award{
        id: "award",
        buyer_id: "buyer",
        member_id: "member",
        membership_number: "AB123456",
        journal_id: "journal",
        points: 1,
        cost_cents: 0,
        price_id: "price",
        eur_per_point: Decimal.new("0.01"),
        awarded_at: ~U[2026-01-01 00:00:00.000000Z],
        reversals: []
      },
      attributes
    )
  end

  defp refund(award, points) do
    {:ok, %MonetaryAmount{cents: cents}} = Award.refund(award, %PointsQuantity{points: points})
    cents
  end

  defp exceeds?(award, points, remaining) do
    Award.refund(award, %PointsQuantity{points: points}) ==
      {:error, {:reversal_exceeds_remaining, %{remaining_points: remaining}}}
  end

  defp reversed(award, points) do
    reversal = %Reversal{
      id: "reversal",
      award_id: award.id,
      points: points,
      refund_cents: refund(award, points),
      reversed_at: award.awarded_at
    }

    %{award | reversals: award.reversals ++ [reversal]}
  end

  defp refunds(award, parts) do
    parts
    |> Enum.reduce(award, &reversed(&2, &1))
    |> Map.fetch!(:reversals)
    |> Enum.map(& &1.refund_cents)
  end
end
