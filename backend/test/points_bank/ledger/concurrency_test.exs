defmodule PointsBank.Ledger.ConcurrencyTest do
  use PointsBank.CommittedCase, async: false

  alias PointsBank.Ledger

  test "simultaneous top-ups of one buyer are all counted" do
    buyer = committed(&buyer_fixture/0)

    results = committed_in_parallel(1..20, fn cents -> top_up(buyer, cents) end)

    balances = for {:ok, top_up} <- results, do: top_up.balance_cents
    assert length(Enum.uniq(balances)) == 20
    assert Enum.max(balances) == Enum.sum(1..20)
    assert committed(fn -> Ledger.prepaid_balance(buyer.id) end) == {:ok, Enum.sum(1..20)}
    assert committed(&Ledger.list_balance_discrepancies/0) == []
  end

  test "journals of one buyer are dated in the order in which they changed the balance" do
    buyer = committed(&buyer_fixture/0)

    results = committed_in_parallel(1..20, fn _ -> top_up(buyer, 1) end)

    top_ups = for {:ok, top_up} <- results, do: top_up
    by_time = Enum.sort_by(top_ups, & &1.occurred_at, DateTime)
    assert Enum.map(by_time, & &1.balance_cents) == Enum.to_list(1..20)
  end

  test "simultaneous journals cannot overdraw a buyer" do
    {buyer, member} =
      committed(fn ->
        buyer = buyer_fixture()
        {:ok, _top_up} = top_up(buyer, 100)
        {buyer, member_fixture()}
      end)

    results = committed_in_parallel(1..10, fn _ -> post_award(buyer, member, 30, 10) end)

    assert Enum.count(results, &match?({:ok, _}, &1)) == 3
    assert Enum.count(results, &(&1 == {:error, :insufficient_balance})) == 7
    assert committed(fn -> Ledger.prepaid_balance(buyer.id) end) == {:ok, 10}
    assert committed(fn -> Ledger.points_balance(member.id) end) == {:ok, 30}
  end

  test "rebuilding balances while journals are posted loses nothing" do
    buyer = committed(&buyer_fixture/0)

    committed_in_parallel(1..20, fn
      n when rem(n, 5) == 0 -> :ok = Ledger.rebuild_balances()
      _n -> {:ok, _top_up} = top_up(buyer, 1)
    end)

    assert committed(fn -> Ledger.prepaid_balance(buyer.id) end) == {:ok, 16}
    assert committed(&Ledger.list_balance_discrepancies/0) == []
  end

  test "simultaneous top-ups with the same key are recorded once" do
    buyer = committed(&buyer_fixture/0)

    results = committed_in_parallel(1..10, fn _ -> Ledger.top_up(buyer.id, 100, "same-key") end)

    assert [{:ok, _top_up}] = Enum.uniq(results)
    assert committed(fn -> Ledger.prepaid_balance(buyer.id) end) == {:ok, 100}
  end

  test "locking and posting outside a transaction are refused" do
    committed(fn ->
      buyer = buyer_fixture()
      {:ok, prepaid} = Ledger.fetch_buyer_account(buyer.id)
      cash = Ledger.programme_account(:programme_cash)
      {:ok, journal} = PointsBank.Ledger.TopUp.journal(cash, prepaid, 100)
      locked = %{locked_at: DateTime.utc_now(), balances: %{prepaid.id => 0}}

      for unsafe <- [
            fn -> Ledger.lock_accounts([prepaid]) end,
            fn -> Ledger.post(journal, locked) end
          ] do
        assert_raise RuntimeError, ~r/inside a transaction/, unsafe
      end
    end)
  end
end
