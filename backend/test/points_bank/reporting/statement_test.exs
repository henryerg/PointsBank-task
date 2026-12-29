defmodule PointsBank.Reporting.StatementTest do
  @moduledoc "The statement domain, without a database."

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias PointsBank.Reporting.{Statement, StatementEntry, StatementPeriod, StatementTotals}

  @january %StatementPeriod{from: ~D[2026-01-01], to: ~D[2026-02-01]}
  @buyer_id "6a3b6b6e-3f0f-4f0e-9a52-0d5a4c7a0001"

  describe "StatementPeriod" do
    test "covers whole UTC days, including the start and excluding the end" do
      assert {:ok, period} = StatementPeriod.new("2026-01-01", "2026-02-01")
      assert period == @january
      assert StatementPeriod.starts_at(period) == ~U[2026-01-01 00:00:00.000000Z]
      assert StatementPeriod.ends_at(period) == ~U[2026-02-01 00:00:00.000000Z]
    end

    test "is closed from the moment it ends" do
      refute StatementPeriod.closed?(@january, ~U[2026-01-31 23:59:59.999999Z])
      assert StatementPeriod.closed?(@january, ~U[2026-02-01 00:00:00.000000Z])
    end

    test "has 1 to 366 days" do
      assert {:ok, _} = StatementPeriod.new(~D[2026-01-01], ~D[2026-01-02])
      assert {:ok, _} = StatementPeriod.new(~D[2024-01-01], ~D[2025-01-01])

      for {from, to} <- [
            {"2026-01-01", "2026-01-01"},
            {"2026-01-02", "2026-01-01"},
            {"2024-01-01", "2025-01-02"},
            {"2026-02-30", "2026-03-01"},
            {"-0001-01-01", "-0001-02-01"},
            {"2026-01-01T00:00:00Z", "2026-02-01"},
            {nil, "2026-02-01"},
            {%{"a" => 1}, ["b"]}
          ] do
        assert StatementPeriod.new(from, to) == {:error, :invalid_period}
      end
    end
  end

  describe "StatementTotals" do
    test "without entries, the balance does not change" do
      assert %{opening_balance_cents: 70, closing_balance_cents: 70, awards_cents: 0} =
               StatementTotals.new(70, [])
    end

    property "closing balance = opening balance + top-ups - awards + reversals" do
      check all opening <- integer(0..1_000_000),
                entries <- list_of(entry()) do
        totals = StatementTotals.new(opening, entries)

        by_hand =
          Enum.reduce(entries, opening, fn
            %{type: :award, amount_cents: cents}, balance -> balance - cents
            %{amount_cents: cents}, balance -> balance + cents
          end)

        assert totals.closing_balance_cents == by_hand

        assert by_hand ==
                 totals.opening_balance_cents + totals.top_ups_cents - totals.awards_cents +
                   totals.reversals_cents
      end
    end
  end

  describe "Statement" do
    property "does not depend on the order in which entries were read" do
      check all entries <- uniq_list_of(entry(), uniq_fun: & &1.id),
                shuffled <- shuffle(entries) do
        closing = StatementTotals.new(1_000_000_000, entries).closing_balance_cents
        assert build(entries, closing) == build(shuffled, closing)
      end
    end

    test "is refused if the entries do not explain the closing balance" do
      assert build([entry(:top_up, 5)], 1_000_000_006) == {:error, :statement_inconsistent}
    end

    test "can be finalized only once the period has ended" do
      figures = %{opening_balance_cents: 0, closing_balance_cents: 0, entries: []}

      assert {:ok, %{status: :open} = open} =
               Statement.new(@buyer_id, @january, ~U[2026-01-31 23:59:59.999999Z], figures)

      assert {:ok, %{status: :closed, id: nil} = closed} =
               Statement.new(@buyer_id, @january, ~U[2026-02-01 00:00:00.000000Z], figures)

      assert Statement.finalize(open, "id") == {:error, :period_not_closed}
      assert {:ok, %{status: :finalized, id: "id"}} = Statement.finalize(closed, "id")
    end
  end

  defp build(entries, closing) do
    Statement.new(@buyer_id, @january, ~U[2026-02-02 00:00:00.000000Z], %{
      opening_balance_cents: 1_000_000_000,
      closing_balance_cents: closing,
      entries: entries
    })
  end

  defp entry(type, cents, at \\ ~U[2026-01-05 00:00:00.000000Z], id \\ Ecto.UUID.generate()),
    do: %StatementEntry{id: id, type: type, occurred_at: at, amount_cents: cents}

  # Few different times, so that entries often share one.
  defp entry do
    gen all type <- member_of(StatementEntry.types()),
            cents <- integer(0..10_000),
            second <- integer(0..3),
            id <- string(?a..?z, length: 8) do
      entry(type, cents, DateTime.add(~U[2026-01-05 00:00:00.000000Z], second), id)
    end
  end
end
