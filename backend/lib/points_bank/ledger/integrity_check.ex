defmodule PointsBank.Ledger.IntegrityCheck do
  @moduledoc """
  Verifies the rules of the ledger from its postings.

  The queries repeat rules that the domain and the database constraints already enforce.
  They share no code with either, so that they can find what those let through.
  """

  alias PointsBank.Repo

  @typedoc """
  A rule that does not hold. `expected` and `actual` are in `unit`.

  | Rule | Concerns | Expected | Actual |
  |---|---|---|---|
  | `journal_without_postings` | journal | | |
  | `unbalanced_journal` | journal, unit | debits | credits |
  | `stored_balance_differs` | account | sum of its postings | stored balance, if any |
  | `negative_balance` | account | zero, the minimum | the lower of both balances |
  | `liabilities_differ_from_assets` | unit | cash, or points issued | owed to buyers and members |
  | `reversed_more_than_awarded` | journal of the award, unit | award | all its reversals |
  """
  @type discrepancy :: %{
          rule: String.t(),
          journal_id: Ecto.UUID.t() | nil,
          account_id: Ecto.UUID.t() | nil,
          account_type: String.t() | nil,
          owner_id: Ecto.UUID.t() | nil,
          unit: String.t() | nil,
          expected: integer() | nil,
          actual: integer() | nil
        }

  @type report :: %{
          checked_at: DateTime.t(),
          journal_count: non_neg_integer(),
          account_count: non_neg_integer(),
          discrepancies: [discrepancy()]
        }

  # Sums are numeric, not bigint, so that corrupt data cannot overflow them.
  @balances """
  SELECT account.id, account.type, account.owner_id, account.unit, stored.balance AS stored,
    coalesce(sum(
      CASE WHEN (posting.direction = 'debit') = (account.type IN ('programme_cash', 'points_issued'))
      THEN posting.amount ELSE -posting.amount END
    ), 0) AS derived
  FROM ledger_accounts account
  LEFT JOIN ledger_postings posting ON posting.account_id = account.id
  LEFT JOIN ledger_account_balances stored ON stored.account_id = account.id
  GROUP BY account.id, stored.balance
  """

  @checks [
    """
    SELECT 'journal_without_postings' AS rule, journal.id AS journal_id
    FROM ledger_journals journal
    WHERE NOT EXISTS (SELECT FROM ledger_postings WHERE journal_id = journal.id)
    ORDER BY journal.id
    """,
    """
    SELECT 'unbalanced_journal' AS rule, journal_id, unit,
      coalesce(sum(amount) FILTER (WHERE direction = 'debit'), 0) AS expected,
      coalesce(sum(amount) FILTER (WHERE direction = 'credit'), 0) AS actual
    FROM ledger_postings
    GROUP BY journal_id, unit
    HAVING coalesce(sum(amount) FILTER (WHERE direction = 'debit'), 0)
      <> coalesce(sum(amount) FILTER (WHERE direction = 'credit'), 0)
    ORDER BY journal_id, unit
    """,
    """
    SELECT 'stored_balance_differs' AS rule, id AS account_id, type AS account_type, owner_id, unit,
      derived AS expected, stored AS actual
    FROM (#{@balances}) balances
    WHERE owner_id IS NOT NULL AND stored IS DISTINCT FROM derived
    ORDER BY type, id
    """,
    """
    SELECT 'negative_balance' AS rule, id AS account_id, type AS account_type, owner_id, unit,
      0 AS expected, least(stored, derived) AS actual
    FROM (#{@balances}) balances
    WHERE owner_id IS NOT NULL AND least(stored, derived) < 0
    ORDER BY type, id
    """,
    """
    SELECT 'liabilities_differ_from_assets' AS rule, unit, assets AS expected, owed AS actual
    FROM (
      SELECT unit,
        sum(derived) FILTER (WHERE type IN ('programme_cash', 'points_issued')) AS assets,
        coalesce(sum(derived) FILTER (WHERE type NOT IN ('programme_cash', 'points_issued')), 0) AS owed
      FROM (#{@balances}) balances
      GROUP BY unit
    ) books
    WHERE assets IS DISTINCT FROM owed
    ORDER BY unit
    """,
    # Debits equal credits, so the debits alone are what a journal moved.
    """
    SELECT 'reversed_more_than_awarded' AS rule, reversed.journal_id, reversed.unit,
      coalesce(awarded.amount, 0) AS expected, reversed.amount AS actual
    FROM (
      SELECT journal.reverses_journal_id AS journal_id, posting.unit, sum(posting.amount) AS amount
      FROM ledger_journals journal
      JOIN ledger_postings posting ON posting.journal_id = journal.id
      WHERE journal.reverses_journal_id IS NOT NULL AND posting.direction = 'debit'
      GROUP BY journal.reverses_journal_id, posting.unit
    ) reversed
    LEFT JOIN (
      SELECT journal_id, unit, sum(amount) AS amount
      FROM ledger_postings WHERE direction = 'debit'
      GROUP BY journal_id, unit
    ) awarded ON awarded.journal_id = reversed.journal_id AND awarded.unit = reversed.unit
    WHERE reversed.amount > coalesce(awarded.amount, 0)
    ORDER BY reversed.journal_id, reversed.unit
    """
  ]

  @fields ~w(rule journal_id account_id account_type owner_id unit expected actual)a

  @doc "Runs every check. The caller provides the snapshot that they share."
  @spec run() :: report()
  def run do
    %{rows: [[checked_at, journal_count, account_count]]} =
      query!("""
      SELECT clock_timestamp(),
        (SELECT count(*) FROM ledger_journals),
        (SELECT count(*) FROM ledger_accounts)
      """)

    %{
      checked_at: checked_at,
      journal_count: journal_count,
      account_count: account_count,
      discrepancies: Enum.flat_map(@checks, &find_discrepancies/1)
    }
  end

  defp find_discrepancies(sql) do
    %{columns: columns, rows: rows} = query!(sql)
    columns = Enum.map(columns, &String.to_existing_atom/1)

    for row <- rows do
      found = columns |> Enum.zip_with(row, &{&1, to_plain(&1, &2)}) |> Map.new()
      Map.merge(Map.new(@fields, &{&1, nil}), found)
    end
  end

  # The job that runs this has its own time limit.
  defp query!(sql), do: Repo.query!(sql, [], timeout: :infinity)

  defp to_plain(column, <<_::128>> = id) when column in [:journal_id, :account_id, :owner_id],
    do: Ecto.UUID.load!(id)

  defp to_plain(_column, %Decimal{} = sum), do: Decimal.to_integer(sum)
  defp to_plain(_column, value), do: value
end
