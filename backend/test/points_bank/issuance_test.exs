defmodule PointsBank.IssuanceTest do
  use PointsBank.DataCase, async: true
  use ExUnitProperties

  alias PointsBank.{Issuance, Ledger, Partners}

  describe "award_points/2" do
    test "moves the cost from the buyer and the points to the member" do
      buyer = funded_buyer_fixture("0.0085", 10_000)
      member = member_fixture()

      assert {:ok, award} = award(buyer, member, 200)

      assert award.buyer_id == buyer.id
      assert award.member_id == member.id
      assert award.membership_number == member.membership_number
      assert {award.points, award.cost_cents, award.reversals} == {200, 170, []}
      assert Ledger.prepaid_balance(buyer.id) == {:ok, 9_830}
      assert Ledger.points_balance(member.id) == {:ok, 200}
      assert totals_by_account_type()["member_obligation"] == 170
      assert_ledger_is_consistent()
    end

    test "keeps the price, and one timestamp for the price, the award and its journal" do
      buyer = funded_buyer_fixture("0.01", 1_000)
      {:ok, price} = Partners.schedule_price(buyer.id, Decimal.new("0.02"), :immediately)

      award = award_fixture(buyer, member_fixture(), 10)

      assert award.price_id == price.id
      assert Decimal.equal?(award.eur_per_point, "0.02")

      assert Ledger.movements([award.journal_id])[award.journal_id].occurred_at ==
               award.awarded_at

      assert {:ok, %{id: id}} = Partners.price_in_force(buyer.id, award.awarded_at)
      assert id == price.id
    end

    test "uses each buyer's own price and adds up in one member balance" do
      [cheap, expensive] = for rate <- ["0.01", "0.03"], do: funded_buyer_fixture(rate, 1_000)
      member = member_fixture()

      assert award_fixture(cheap, member, 100).cost_cents == 100
      assert award_fixture(expensive, member, 100).cost_cents == 300
      assert Ledger.points_balance(member.id) == {:ok, 200}
      assert_ledger_is_consistent()
    end

    test "rounds fractional cents half to even" do
      buyer = funded_buyer_fixture("0.005", 1_000)
      member = member_fixture()

      # 0.5, 1.5 and 2.5 cents
      assert for(points <- [1, 3, 5], do: award_fixture(buyer, member, points).cost_cents) ==
               [0, 2, 2]

      assert_ledger_is_consistent()
    end

    test "is possible without funds only if it costs nothing" do
      buyer = buyer_fixture()
      price_fixture(buyer, "0.004")

      assert award_fixture(buyer, member_fixture(), 1).cost_cents == 0

      assert award(buyer, member_fixture(), 2) ==
               {:error, {:insufficient_balance, %{required_cents: 1, available_cents: 0}}}
    end

    test "is rejected when it costs more than the balance, and changes nothing" do
      buyer = funded_buyer_fixture("0.01", 100)
      member = member_fixture()

      assert award(buyer, member, 101) ==
               {:error, {:insufficient_balance, %{required_cents: 101, available_cents: 100}}}

      assert Ledger.prepaid_balance(buyer.id) == {:ok, 100}
      assert Ledger.points_balance(member.id) == {:ok, 0}
      assert {:ok, %{awards: []}} = Issuance.list_awards(buyer.id)

      assert {:ok, _award} = award(buyer, member, 100)
      assert Ledger.prepaid_balance(buyer.id) == {:ok, 0}
    end

    test "is rejected without a price in force" do
      buyer = buyer_fixture()
      {:ok, _top_up} = top_up(buyer, 1_000)

      {:ok, _price} =
        Partners.schedule_price(buyer.id, Decimal.new("0.01"), ~U[2999-01-01 00:00:00Z])

      assert award(buyer, member_fixture(), 1) == {:error, :no_price_in_force}
    end

    test "is rejected for unknown or malformed identifiers and points" do
      buyer = funded_buyer_fixture("0.01", 1_000)
      member = member_fixture()

      assert award(%{id: Ecto.UUID.generate()}, member, 1) == {:error, :buyer_not_found}
      assert award(%{id: "nonsense"}, member, 1) == {:error, :buyer_not_found}
      assert award(buyer, %{membership_number: "ZZ999999"}, 1) == {:error, :member_not_found}

      assert award(buyer, %{membership_number: "?"}, 1) ==
               {:error, :invalid_membership_number}

      for points <- [0, -1, 1.5, "1", nil] do
        assert award(buyer, member, points) == {:error, :invalid_points}
      end
    end

    test "is rejected when its cost exceeds the supported range" do
      buyer = funded_buyer_fixture("9999", 1_000)

      assert award(buyer, member_fixture(), 9_007_199_254_740_991) == {:error, :cost_out_of_range}
    end
  end

  describe "a repeated award" do
    setup do
      %{buyer: funded_buyer_fixture("0.01", 1_000), member: member_fixture()}
    end

    test "returns the original, even after a price change and a reversal", context do
      {:ok, original} = award(context.buyer, context.member, 100, "key-1")
      {:ok, _price} = Partners.schedule_price(context.buyer.id, Decimal.new("0.05"), :immediately)
      {:ok, _reversal} = reverse(original, 40)

      assert {:ok, repeated} = award(context.buyer, context.member, 100, "key-1")
      assert %{repeated | reversals: []} == original
      assert Ledger.prepaid_balance(context.buyer.id) == {:ok, 940}
      assert {:ok, %{awards: [_only_one]}} = Issuance.list_awards(context.buyer.id)
    end

    test "recognizes the same membership number written differently", context do
      {:ok, original} = award(context.buyer, context.member, 100, "key-1")
      same = %{membership_number: " #{String.downcase(context.member.membership_number)} "}

      assert award(context.buyer, same, 100, "key-1") == {:ok, original}
    end

    test "with other content is a conflict", context do
      {:ok, _award} = award(context.buyer, context.member, 100, "key-1")

      assert award(context.buyer, context.member, 101, "key-1") == {:error, :idempotency_conflict}

      assert award(context.buyer, member_fixture(), 100, "key-1") ==
               {:error, :idempotency_conflict}

      assert Ledger.prepaid_balance(context.buyer.id) == {:ok, 900}
    end

    test "succeeds after a failure, because a failure does not use up the key", context do
      assert {:error, {:insufficient_balance, _}} =
               award(context.buyer, context.member, 1_500, "key-1")

      {:ok, _top_up} = top_up(context.buyer, 500)

      assert {:ok, %{cost_cents: 1_500}} = award(context.buyer, context.member, 1_500, "key-1")
    end

    test "needs a key", context do
      assert award(context.buyer, context.member, 1, nil) == {:error, :idempotency_key_required}
      assert award(context.buyer, context.member, 1, "") == {:error, :invalid_idempotency_key}
    end
  end

  describe "reverse_award/3" do
    setup do
      buyer = funded_buyer_fixture("0.0085", 10_000)
      member = member_fixture()
      %{buyer: buyer, member: member, award: award_fixture(buyer, member, 200)}
    end

    test "in full restores both balances exactly", %{award: award} = context do
      assert {:ok, reversal} = reverse(award, 200)

      assert {reversal.points, reversal.refund_cents} == {200, 170}
      assert reversal.award_id == award.id
      assert Ledger.prepaid_balance(context.buyer.id) == {:ok, 10_000}
      assert Ledger.points_balance(context.member.id) == {:ok, 0}
      assert totals_by_account_type()["member_obligation"] == 0
      assert_ledger_is_consistent()
    end

    test "in part refunds a share and leaves the award as it was", %{award: award} = context do
      {:ok, first} = reverse(award, 50)
      {:ok, second} = reverse(award, 25)

      # 42.5 and 63.75 cents in total
      assert {first.refund_cents, second.refund_cents} == {42, 22}
      assert Ledger.points_balance(context.member.id) == {:ok, 125}

      assert {:ok, %{awards: [listed]}} = Issuance.list_awards(context.buyer.id)
      assert %{listed | reversals: []} == award
      assert listed.reversals == [first, second]
    end

    test "uses the original price after the buyer's price has changed",
         %{award: award} = context do
      {:ok, _price} = Partners.schedule_price(context.buyer.id, Decimal.new("5"), :immediately)

      assert {:ok, %{refund_cents: 85}} = reverse(award, 100)
      assert {:ok, %{refund_cents: 85}} = reverse(award, 100)
      assert Ledger.prepaid_balance(context.buyer.id) == {:ok, 10_000}
    end

    test "of more points than remain is rejected and changes nothing",
         %{award: award} = context do
      {:ok, _reversal} = reverse(award, 150)

      assert reverse(award, 51) ==
               {:error, {:reversal_exceeds_remaining, %{remaining_points: 50}}}

      assert Ledger.points_balance(context.member.id) == {:ok, 50}
      assert {:ok, _reversal} = reverse(award, 50)

      assert reverse(award, 1) ==
               {:error, {:reversal_exceeds_remaining, %{remaining_points: 0}}}

      assert_ledger_is_consistent()
    end

    test "is recorded even when it refunds zero cents", %{buyer: buyer, member: member} do
      price_fixture(buyer, "0.0001", ~U[2021-01-01 00:00:00.000000Z])
      award = award_fixture(buyer, member, 100)
      assert award.cost_cents == 1

      assert for(_ <- 1..2, {:ok, reversal} = reverse(award, 50), do: reversal.refund_cents) == [
               0,
               1
             ]

      assert_ledger_is_consistent()
    end

    test "requires a positive number of points", %{award: award} do
      for points <- [0, -1, 1.5, "1", nil] do
        assert reverse(award, points) == {:error, :invalid_points}
      end
    end

    test "is limited to the buyer's own awards", %{award: award} do
      other = buyer_fixture("Other")

      assert reverse(%{award | buyer_id: other.id}, 1) == {:error, :award_not_found}
      assert reverse(%{award | id: Ecto.UUID.generate()}, 1) == {:error, :award_not_found}
      assert reverse(%{award | id: "nonsense"}, 1) == {:error, :award_not_found}
    end

    test "is not repeated for the same key", %{award: award} = context do
      {:ok, original} = reverse(award, 50, "key-1")
      {:ok, _later} = reverse(award, 150)

      assert reverse(award, 50, "key-1") == {:ok, original}
      assert Ledger.points_balance(context.member.id) == {:ok, 0}
    end

    test "with a used key is a conflict for other points or another award", context do
      other_award = award_fixture(context.buyer, context.member, 200)
      {:ok, _reversal} = reverse(context.award, 50, "key-1")

      assert reverse(context.award, 51, "key-1") == {:error, :idempotency_conflict}
      assert reverse(other_award, 50, "key-1") == {:error, :idempotency_conflict}
    end
  end

  test "nothing remains of an award when the surrounding transaction fails" do
    buyer = funded_buyer_fixture("0.01", 1_000)
    member = member_fixture()

    assert Repo.transact(fn ->
             {:ok, award} = award(buyer, member, 100, "key-1")
             {:ok, _reversal} = reverse(award, 10, "key-1")
             {:error, :failed_afterwards}
           end) == {:error, :failed_afterwards}

    assert Ledger.prepaid_balance(buyer.id) == {:ok, 1_000}
    assert Ledger.points_balance(member.id) == {:ok, 0}

    # Only the top-up of the fixture is left.
    for {table, count} <- [awards: 0, reversals: 0, ledger_journals: 1, idempotency_keys: 1] do
      assert {table, Repo.aggregate(to_string(table), :count)} == {table, count}
    end
  end

  property "awards and reversals never change what the programme owes in total" do
    check all operations <- list_of(operation(), min_length: 1, max_length: 15), max_runs: 40 do
      buyers = for rate <- ["0.0085", "0.012345"], do: funded_buyer_fixture(rate, 1_000)
      members = for _ <- 1..2, do: member_fixture()
      funds = totals_by_account_type()["programme_cash"]

      awards =
        Enum.reduce(operations, [], fn
          {:award, buyer, member, points}, awards ->
            # Fails when the balance runs out, which must leave no trace.
            case award(Enum.at(buyers, buyer), Enum.at(members, member), points) do
              {:ok, award} -> [award | awards]
              {:error, {:insufficient_balance, _}} -> awards
            end

          {:reverse, index, _, points}, awards ->
            # Fails when too few points remain, with the same requirement.
            if award = Enum.at(awards, index), do: reverse(award, points)
            awards
        end)

      totals = totals_by_account_type()
      assert totals["programme_cash"] == funds
      assert totals["buyer_prepaid"] + totals["member_obligation"] == funds
      assert_ledger_is_consistent()

      # Reversing whatever is left returns every cent and every point.
      for buyer <- buyers, {:ok, page} = Issuance.list_awards(buyer.id), award <- page.awards do
        remaining = award.points - Enum.sum_by(award.reversals, & &1.points)
        if remaining > 0, do: {:ok, _} = reverse(award, remaining)
      end

      assert length(awards) <= length(operations)
      for buyer <- buyers, do: assert(Ledger.prepaid_balance(buyer.id) == {:ok, 1_000})
      for member <- members, do: assert(Ledger.points_balance(member.id) == {:ok, 0})
    end
  end

  describe "list_awards/2" do
    test "pages through a buyer's awards, newest first" do
      buyer = funded_buyer_fixture("0.01", 1_000)
      member = member_fixture()
      _other_buyers_award = award_fixture(funded_buyer_fixture("0.01", 10), member, 1)
      ids = for points <- 1..5, do: award_fixture(buyer, member, points).id
      newest_first = Enum.reverse(ids)

      {:ok, first} = Issuance.list_awards(buyer.id, limit: 2)
      {:ok, second} = Issuance.list_awards(buyer.id, limit: 2, cursor: first.next_cursor)
      {:ok, third} = Issuance.list_awards(buyer.id, limit: 2, cursor: second.next_cursor)

      assert Enum.flat_map([first, second, third], & &1.awards) |> Enum.map(& &1.id) ==
               newest_first

      assert third.next_cursor == nil
    end

    test "has no next page when the last one is exactly full" do
      buyer = funded_buyer_fixture("0.01", 1_000)
      award_fixture(buyer, member_fixture(), 1)

      assert {:ok, %{awards: [_], next_cursor: nil}} = Issuance.list_awards(buyer.id, limit: 1)
    end

    test "rejects unknown buyers and invalid pages" do
      buyer = buyer_fixture()

      assert Issuance.list_awards(Ecto.UUID.generate()) == {:error, :buyer_not_found}

      for options <- [
            [limit: 0],
            [limit: 101],
            [limit: "x"],
            [cursor: "x"],
            [cursor: unique_key()]
          ] do
        assert Issuance.list_awards(buyer.id, options) == {:error, :invalid_page}
      end
    end
  end

  defp operation do
    one_of([
      tuple({constant(:award), integer(0..1), integer(0..1), integer(1..60_000)}),
      tuple({constant(:reverse), integer(0..5), constant(0), integer(1..30_000)})
    ])
  end
end
