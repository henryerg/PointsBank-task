defmodule PointsBank.LedgerAssertions do
  @moduledoc """
  Checks the invariants of the whole ledger, reading its tables directly.
  """

  use Boundary, top_level?: true, check: [in: false, out: false]

  import ExUnit.Assertions

  alias PointsBank.Ledger.IntegrityCheck
  alias PointsBank.Repo

  @doc """
  Asserts that both books close, that the programme owes exactly what it was paid, and
  that the reconciliation finds nothing wrong.
  """
  def assert_ledger_is_consistent do
    totals = totals_by_account_type()

    assert totals["programme_cash"] == totals["buyer_prepaid"] + totals["member_obligation"]
    assert totals["points_issued"] == totals["member_points"]
    assert Enum.all?(totals, fn {_type, total} -> total >= 0 end)
    assert IntegrityCheck.run().discrepancies == []
  end

  @doc "The balance of all accounts of each type, positive on the type's normal side."
  def totals_by_account_type do
    %{rows: rows} =
      Repo.query!("""
      SELECT account.type,
        coalesce(sum(
          CASE WHEN (posting.direction = 'debit') = (account.type IN ('programme_cash', 'points_issued'))
          THEN posting.amount ELSE -posting.amount END
        ), 0)::bigint
      FROM ledger_accounts account
      LEFT JOIN ledger_postings posting ON posting.account_id = account.id
      GROUP BY account.type
      """)

    Map.merge(%{"buyer_prepaid" => 0, "member_points" => 0}, Map.new(rows, &List.to_tuple/1))
  end
end
