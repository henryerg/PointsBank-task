defmodule PointsBank.Issuance.ConcurrencyTest do
  @moduledoc """
  Every operation here runs in its own process, on its own database connection, and
  commits its own transaction.
  """

  use PointsBank.CommittedCase, async: false

  alias PointsBank.{Issuance, Ledger, Partners}

  test "the operations really run on separate connections" do
    pids =
      committed_in_parallel(1..5, fn _ ->
        %{rows: [[pid]]} = Repo.query!("SELECT pg_backend_pid() FROM pg_sleep(0.1)")
        pid
      end)

    assert length(Enum.uniq(pids)) == 5
  end

  test "two awards that together exceed the balance: exactly one succeeds" do
    for _ <- 1..10 do
      {buyer, member} = committed(fn -> {funded_buyer_fixture("0.01", 100), member_fixture()} end)

      results = committed_in_parallel(1..2, fn _ -> award(buyer, member, 60) end)

      assert [{:ok, _award}] = Enum.filter(results, &match?({:ok, _}, &1))

      assert [{:error, {:insufficient_balance, %{required_cents: 60, available_cents: 40}}}] =
               Enum.filter(results, &match?({:error, _}, &1))

      assert balances(buyer, member) == {40, 60}
    end

    committed(&assert_ledger_is_consistent/0)
  end

  test "many awards cannot overspend a balance" do
    {buyer, member} = committed(fn -> {funded_buyer_fixture("0.01", 100), member_fixture()} end)

    results = committed_in_parallel(1..15, fn _ -> award(buyer, member, 15) end)

    assert Enum.count(results, &match?({:ok, _}, &1)) == 6
    assert balances(buyer, member) == {10, 90}
    committed(&assert_ledger_is_consistent/0)
  end

  test "awards from different buyers to one member are all counted" do
    {buyers, member} =
      committed(fn ->
        {for(_ <- 1..12, do: funded_buyer_fixture("0.01", 100)), member_fixture()}
      end)

    results = committed_in_parallel(buyers, fn buyer -> award(buyer, member, 10) end)

    assert Enum.all?(results, &match?({:ok, _}, &1))
    assert committed(fn -> Ledger.points_balance(member.id) end) == {:ok, 120}
    committed(&assert_ledger_is_consistent/0)
  end

  test "two reversals of one award cannot reverse more than it contains" do
    for _ <- 1..10 do
      {buyer, member} = committed(fn -> {funded_buyer_fixture("0.01", 100), member_fixture()} end)
      award = committed(fn -> award_fixture(buyer, member, 100) end)

      results = committed_in_parallel(1..2, fn _ -> reverse(award, 60) end)

      assert Enum.count(results, &match?({:ok, _}, &1)) == 1

      assert {:error, {:reversal_exceeds_remaining, %{remaining_points: 40}}} in results
      assert balances(buyer, member) == {60, 40}
    end

    committed(&assert_ledger_is_consistent/0)
  end

  test "simultaneous partial reversals share the cost without losing a cent" do
    {buyer, member} =
      committed(fn -> {funded_buyer_fixture("0.0333", 1_000), member_fixture()} end)

    award = committed(fn -> award_fixture(buyer, member, 10) end)

    results = committed_in_parallel(1..12, fn _ -> reverse(award, 1) end)

    refunds = for {:ok, reversal} <- results, do: reversal.refund_cents
    assert length(refunds) == 10
    assert Enum.sum(refunds) == award.cost_cents
    assert balances(buyer, member) == {1_000, 0}
    committed(&assert_ledger_is_consistent/0)
  end

  test "simultaneous copies of one award request create one award" do
    {buyer, member} = committed(fn -> {funded_buyer_fixture("0.01", 1_000), member_fixture()} end)

    results = committed_in_parallel(1..10, fn _ -> award(buyer, member, 100, "same-key") end)

    assert [{:ok, _award}] = Enum.uniq(results)
    assert balances(buyer, member) == {900, 100}
    assert committed(fn -> Repo.aggregate("awards", :count) end) == 1
  end

  test "simultaneous copies of one reversal request create one reversal" do
    {buyer, member} = committed(fn -> {funded_buyer_fixture("0.01", 100), member_fixture()} end)
    award = committed(fn -> award_fixture(buyer, member, 100) end)

    results = committed_in_parallel(1..10, fn _ -> reverse(award, 30, "same-key") end)

    assert [{:ok, %{refund_cents: 30}}] = Enum.uniq(results)
    assert balances(buyer, member) == {30, 70}
  end

  test "of simultaneous requests with one key and different content, one wins" do
    {buyer, member} = committed(fn -> {funded_buyer_fixture("0.01", 1_000), member_fixture()} end)

    results =
      committed_in_parallel(1..8, fn points -> award(buyer, member, points, "same-key") end)

    assert Enum.count(results, &match?({:ok, _}, &1)) == 1
    assert Enum.count(results, &(&1 == {:error, :idempotency_conflict})) == 7
  end

  test "a request waiting for a failed one with the same key takes its place" do
    {buyer, member} = committed(fn -> {funded_buyer_fixture("0.01", 100), member_fixture()} end)
    test = self()

    first =
      Task.async(fn ->
        committed(fn ->
          Repo.transact(fn ->
            {:ok, _award} = award(buyer, member, 100, "same-key")
            send(test, :claimed)
            Process.sleep(200)
            {:error, :failed}
          end)
        end)
      end)

    assert_receive :claimed, 5_000
    assert {:ok, _award} = committed(fn -> award(buyer, member, 100, "same-key") end)
    assert Task.await(first) == {:error, :failed}
    assert balances(buyer, member) == {0, 100}
  end

  test "mixed operations on shared buyers and members neither deadlock nor drift" do
    {buyers, members, awards} =
      committed(fn ->
        buyers = for _ <- 1..3, do: funded_buyer_fixture("0.0085", 10_000)
        members = for _ <- 1..3, do: member_fixture()
        awards = for buyer <- buyers, member <- members, do: award_fixture(buyer, member, 100)
        {buyers, members, awards}
      end)

    results =
      committed_in_parallel(1..45, fn n ->
        case rem(n, 3) do
          0 -> top_up(Enum.at(buyers, rem(n, 9) |> div(3)), 7)
          1 -> award(Enum.random(buyers), Enum.random(members), 50)
          2 -> reverse(Enum.random(awards), 1)
        end
      end)

    assert Enum.all?(results, &match?({:ok, _}, &1))
    committed(&assert_ledger_is_consistent/0)
  end

  test "an award always has the price in force at its own time" do
    {buyer, member} =
      committed(fn -> {funded_buyer_fixture("0.01", 100_000), member_fixture()} end)

    committed_in_parallel(1..20, fn
      n when rem(n, 4) == 0 ->
        {:ok, _price} = Partners.schedule_price(buyer.id, Decimal.new("0.0#{n}"), :immediately)

      _n ->
        {:ok, _award} = award(buyer, member, 10)
    end)

    committed(fn ->
      {:ok, %{awards: awards}} = Issuance.list_awards(buyer.id)
      assert length(awards) == 15

      for award <- awards do
        assert {:ok, price} = Partners.price_in_force(buyer.id, award.awarded_at)
        assert price.id == award.price_id
      end
    end)
  end

  defp balances(buyer, member) do
    committed(fn ->
      {:ok, cents} = Ledger.prepaid_balance(buyer.id)
      {:ok, points} = Ledger.points_balance(member.id)
      {cents, points}
    end)
  end
end
