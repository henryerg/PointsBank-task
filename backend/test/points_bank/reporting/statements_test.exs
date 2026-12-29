defmodule PointsBank.Reporting.StatementsTest do
  use PointsBank.DataCase, async: true
  use Oban.Testing, repo: PointsBank.Repo

  alias PointsBank.{Issuance, Ledger, Partners, Reporting}
  alias PointsBank.Reporting.Workers.StatementNotificationWorker

  @january ["2026-01-01", "2026-02-01"]
  @february ["2026-02-01", "2026-03-01"]

  describe "read_statement/3" do
    test "opens with the earlier balance and closes with the entries applied" do
      %{buyer: buyer, member: member} = active_buyer()

      assert {:ok, january} = read(buyer, @january)
      assert january.status == :closed
      assert january.id == nil

      assert Map.from_struct(january.totals) == %{
               opening_balance_cents: 0,
               top_ups_cents: 10_000,
               awards_cents: 300,
               reversals_cents: 0,
               closing_balance_cents: 9_700
             }

      assert [
               %{type: :top_up, amount_cents: 10_000, points: nil, eur_per_point: nil},
               %{type: :award, amount_cents: 100, points: 100} = first,
               %{type: :award, amount_cents: 200, points: 100} = second
             ] = january.entries

      assert first.membership_number == member.membership_number
      assert Decimal.equal?(first.eur_per_point, "0.01")
      assert Decimal.equal?(second.eur_per_point, "0.02")
    end

    test "shows a reversal in the period in which it happened" do
      %{buyer: buyer, awards: [award | _]} = active_buyer()
      {:ok, before} = read(buyer, @january)

      {:ok, reversal} = reverse(award, 40)
      backdate(reversal, ~U[2026-02-10 12:00:00.000000Z])

      assert read_figures(buyer, @january) == figures(before)
      assert {:ok, february} = read(buyer, @february)

      assert %{
               opening_balance_cents: 9_700,
               top_ups_cents: 0,
               awards_cents: 0,
               reversals_cents: 40,
               closing_balance_cents: 9_740
             } = february.totals

      assert [%{type: :reversal, amount_cents: 40, points: 40} = entry] = february.entries
      assert entry.award_id == award.id
      assert Decimal.equal?(entry.eur_per_point, "0.01")
    end

    test "includes the first moment of the period and excludes the last" do
      buyer = buyer_fixture()

      for {cents, at} <- [
            {1, ~U[2025-12-31 23:59:59.999999Z]},
            {20, ~U[2026-01-01 00:00:00.000000Z]},
            {300, ~U[2026-01-31 23:59:59.999999Z]},
            {4_000, ~U[2026-02-01 00:00:00.000000Z]}
          ] do
        {:ok, top_up} = top_up(buyer, cents)
        backdate(top_up, at)
      end

      assert {:ok, %{totals: january}} = read(buyer, @january)

      assert %{opening_balance_cents: 1, top_ups_cents: 320, closing_balance_cents: 321} = january
      assert {:ok, %{totals: %{opening_balance_cents: 321}}} = read(buyer, @february)
    end

    test "assigns awards, and each reversal of one award, to the period of their own time" do
      buyer = funded_buyer_fixture("0.01", 1_000, ~U[2025-12-01 00:00:00.000000Z])
      member = member_fixture()
      january = award_fixture(buyer, member, 100)
      february = award_fixture(buyer, member, 200)
      {:ok, last_of_january} = reverse(january, 10)
      {:ok, first_of_february} = reverse(january, 20)

      backdate(january, ~U[2026-01-01 00:00:00.000000Z])
      backdate(february, ~U[2026-02-01 00:00:00.000000Z])
      backdate(last_of_january, ~U[2026-01-31 23:59:59.999999Z])
      backdate(first_of_february, ~U[2026-02-01 00:00:00.000000Z])

      assert {:ok, %{entries: entries, totals: totals}} = read(buyer, @january)
      assert Enum.map(entries, & &1.id) == [january.id, last_of_january.id]
      assert %{awards_cents: 100, reversals_cents: 10, closing_balance_cents: 910} = totals

      assert {:ok, %{entries: entries, totals: totals}} = read(buyer, @february)

      assert Enum.sort(Enum.map(entries, & &1.id)) ==
               Enum.sort([february.id, first_of_february.id])

      assert %{opening_balance_cents: 910, awards_cents: 200, reversals_cents: 20} = totals
    end

    test "adds up amounts that were rounded one by one" do
      buyer = funded_buyer_fixture("0.0085", 1_000)
      member = member_fixture()

      # 0.85 cents each, charged as 1. Rounding their sum would give 3 cents.
      for day <- 2..5 do
        buyer
        |> award_fixture(member, 1)
        |> backdate(DateTime.new!(Date.new!(2026, 1, day), ~T[00:00:00.000000]))
      end

      assert {:ok, statement} = read(buyer, @january)
      assert Enum.map(statement.entries, & &1.amount_cents) == [1, 1, 1, 1]
      assert statement.totals.awards_cents == 4
    end

    test "shows awards and reversals of zero cents" do
      buyer = funded_buyer_fixture("0.001", 1_000)
      award = award_fixture(buyer, member_fixture(), 1)
      {:ok, reversal} = reverse(award, 1)
      backdate(award, ~U[2026-01-02 00:00:00.000000Z])
      backdate(reversal, ~U[2026-01-03 00:00:00.000000Z])

      assert {:ok, %{entries: entries, totals: %{awards_cents: 0, reversals_cents: 0}}} =
               read(buyer, @january)

      assert [
               %{type: :award, amount_cents: 0, points: 1},
               %{type: :reversal, amount_cents: 0, points: 1}
             ] = entries
    end

    test "is open while the period lasts and contains everything so far" do
      buyer = funded_buyer_fixture("0.01", 1_000)
      today = Date.utc_today()

      assert {:ok, %{status: :open} = statement} =
               read(buyer, [Date.add(today, -1), Date.add(today, 2)])

      assert statement.totals.closing_balance_cents == 1_000

      # A period that has not begun opens and closes with the current balance.
      assert {:ok, %{status: :open, entries: [], totals: totals}} =
               read(buyer, [Date.add(today, 5), Date.add(today, 6)])

      assert totals.opening_balance_cents == 1_000
      assert totals.closing_balance_cents == 1_000
    end

    test "contains nothing of other buyers" do
      %{buyer: buyer, member: member} = active_buyer()
      {:ok, before} = read(buyer, @january)

      other = funded_buyer_fixture("0.01", 1_000)
      award = other |> award_fixture(member, 10) |> backdate(~U[2026-01-15 00:00:00.000000Z])
      {:ok, reversal} = reverse(award, 5)
      backdate(reversal, ~U[2026-01-16 00:00:00.000000Z])

      assert read_figures(buyer, @january) == figures(before)
    end

    test "is refused if the entries do not agree with the ledger" do
      buyer = buyer_fixture()
      member = member_fixture()
      {:ok, _} = top_up(buyer, 100)
      # A journal without an award.
      {:ok, _} = post_award(buyer, member, 10, 10)
      today = Date.utc_today()

      log =
        ExUnit.CaptureLog.capture_log(fn ->
          assert read(buyer, [today, Date.add(today, 2)]) == {:error, :statement_inconsistent}
        end)

      assert log =~ "does not agree with the ledger"
    end

    test "requires a known buyer and a valid period" do
      buyer = buyer_fixture()

      assert Reporting.read_statement("x", "2026-01-01", "2026-02-01") ==
               {:error, :buyer_not_found}

      assert read(buyer, ["2026-02-01", "2026-01-01"]) == {:error, :invalid_period}
    end
  end

  describe "finalize_statement/3" do
    test "stores exactly what was read before, and schedules one notification" do
      %{buyer: buyer} = active_buyer()
      {:ok, draft} = read(buyer, @january)

      assert {:ok, {:finalized, statement}} = finalize(buyer, @january)
      assert statement.status == :finalized
      assert figures(statement) == figures(draft)
      assert read(buyer, @january) == {:ok, statement}

      assert [job] = all_enqueued(worker: StatementNotificationWorker)
      assert job.args == %{"statement_id" => statement.id}
    end

    test "repeating it returns the same statement and notifies nobody again" do
      %{buyer: buyer} = active_buyer()
      {:ok, {:finalized, statement}} = finalize(buyer, @january)

      assert finalize(buyer, @january) == {:ok, {:already_finalized, statement}}
      assert length(all_enqueued(worker: StatementNotificationWorker)) == 1
      assert Repo.aggregate("statements", :count) == 1
    end

    test "later prices, awards and reversals leave it unchanged" do
      %{buyer: buyer, member: member, awards: [award | _]} = active_buyer()
      {:ok, {:finalized, statement}} = finalize(buyer, @january)

      {:ok, _} = Partners.schedule_price(buyer.id, Decimal.new("5"), :immediately)
      {:ok, _} = award(buyer, member, 10)
      {:ok, _} = reverse(award, 100)

      assert read(buyer, @january) == {:ok, statement}

      # The ledger itself still gives the same figures.
      {:ok, account} = Ledger.fetch_buyer_account(buyer.id)

      assert Ledger.balance_before(account, ~U[2026-02-01 00:00:00.000000Z]) ==
               statement.totals.closing_balance_cents
    end

    test "is refused until the period has ended" do
      buyer = buyer_fixture()
      today = Date.utc_today()

      assert finalize(buyer, [today, Date.add(today, 1)]) == {:error, :period_not_closed}
      assert finalize(buyer, ["2026-01-01", "x"]) == {:error, :invalid_period}
      assert Repo.aggregate("statements", :count) == 0
      assert all_enqueued() == []
    end

    test "PostgreSQL rejects changes to it, and postings dated before its end" do
      %{buyer: buyer, member: member} = active_buyer()
      {:ok, _} = finalize(buyer, @january)

      for sql <- ["UPDATE statements SET awards_cents = 0", "DELETE FROM statements"] do
        assert_raise Postgrex.Error, ~r/append-only/, fn ->
          Repo.transact(fn -> Repo.query!(sql) end)
        end
      end

      assert_raise Postgrex.Error, ~r/is closed until 2026-02-01/, fn ->
        post_dated(buyer, 5, ~U[2026-01-31 23:59:59.999999Z])
      end

      assert {:ok, _} = post_dated(buyer, 5, ~U[2026-02-01 00:00:00.000000Z])
      assert {:ok, _} = award(buyer, member, 1)
    end

    test "PostgreSQL rejects a statement whose figures do not add up" do
      %{buyer: buyer} = active_buyer()
      {:ok, {:finalized, statement}} = finalize(buyer, @january)

      for change <- [
            "closing_balance_cents + 1, period_to",
            "closing_balance_cents, '2999-01-01'"
          ] do
        assert_raise Postgrex.Error, ~r/closing_balance_follows|period_has_ended/, fn ->
          Repo.transact(fn ->
            Repo.query!(
              """
              INSERT INTO statements (id, buyer_id, period_from, finalized_at, entries,
                opening_balance_cents, top_ups_cents, awards_cents, reversals_cents,
                closing_balance_cents, period_to)
              SELECT gen_random_uuid(), gen_random_uuid(), period_from, finalized_at, entries,
                opening_balance_cents, top_ups_cents, awards_cents, reversals_cents, #{change}
              FROM statements WHERE id = $1
              """,
              [Ecto.UUID.dump!(statement.id)]
            )
          end)
        end
      end
    end
  end

  test "a clock that was set back cannot date a journal in a closed period" do
    buyer = funded_buyer_fixture("0.01", 100)
    {:ok, account} = Ledger.fetch_buyer_account(buyer.id)
    # Closed beyond the present, which is how it looks to a clock that was set back.
    closed_until = DateTime.add(DateTime.utc_now(), 1, :hour)

    Repo.query!("UPDATE ledger_account_balances SET closed_until = $1 WHERE account_id = $2", [
      closed_until,
      Ecto.UUID.dump!(account.id)
    ])

    assert {:ok, %{occurred_at: ^closed_until}} = top_up(buyer, 1)
    assert %{awarded_at: ^closed_until} = award_fixture(buyer, member_fixture(), 1)
  end

  test "an account cannot be closed until a moment in the future" do
    buyer = buyer_fixture()
    {:ok, account} = Ledger.fetch_buyer_account(buyer.id)

    assert_raise ArgumentError, fn ->
      Repo.transact(fn ->
        locked = Ledger.lock_accounts([account])
        Ledger.close_until(account, DateTime.add(locked.locked_at, 1), locked)
      end)
    end
  end

  # A top-up and two awards in January, before and after a change of price.
  defp active_buyer do
    buyer = funded_buyer_fixture("0.01", 10_000, ~U[2026-01-02 09:00:00.000000Z])
    member = member_fixture()

    first = award_fixture(buyer, member, 100)
    {:ok, _} = Partners.schedule_price(buyer.id, Decimal.new("0.02"), :immediately)
    second = award_fixture(buyer, member, 100)

    backdate(first, ~U[2026-01-10 09:00:00.000000Z])
    backdate(second, ~U[2026-01-20 09:00:00.000000Z])

    {:ok, %{awards: [second, first]}} = Issuance.list_awards(buyer.id)
    %{buyer: buyer, member: member, awards: [first, second]}
  end

  defp read(buyer, [from, to]), do: Reporting.read_statement(buyer.id, from, to)
  defp finalize(buyer, [from, to]), do: Reporting.finalize_statement(buyer.id, from, to)

  defp read_figures(buyer, period) do
    {:ok, statement} = read(buyer, period)
    figures(statement)
  end

  defp figures(statement), do: {statement.totals, statement.entries}

  # What a bug that ignored the time of the lock would do.
  defp post_dated(buyer, cents, at) do
    {:ok, account} = Ledger.fetch_buyer_account(buyer.id)
    cash = Ledger.programme_account(:programme_cash)
    {:ok, journal} = Ledger.TopUp.journal(cash, account, cents)

    Repo.transact(fn ->
      Ledger.post(journal, %{Ledger.lock_accounts([account]) | locked_at: at})
    end)
  end
end
