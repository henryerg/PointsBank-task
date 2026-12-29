defmodule PointsBank.Ledger.DatabaseConstraintsTest do
  @moduledoc """
  Writes to the ledger tables with plain SQL, bypassing the domain, to show what
  PostgreSQL rejects on its own.
  """

  use PointsBank.CommittedCase, async: false

  alias PointsBank.Ledger

  # A rejected commit closes the connection, which Postgrex logs as an error.
  @moduletag :capture_log

  setup do
    committed(fn ->
      buyer = buyer_fixture()
      {:ok, top_up} = Ledger.top_up(buyer.id, 1_000)
      %{buyer: buyer, journal_id: top_up.id}
    end)
  end

  describe "at commit" do
    test "an unbalanced journal is rejected and leaves nothing behind" do
      assert violation(fn ->
               journal = insert_journal()
               insert_posting(journal, "programme_cash", "eur_cents", "debit", 100)
               insert_posting(journal, "member_obligation", "eur_cents", "credit", 99)
             end) == {:check_violation, "journal_is_balanced"}

      assert count("ledger_journals") == 1
      assert count("ledger_postings") == 2
    end

    test "units do not make up for each other" do
      assert violation(fn ->
               journal = insert_journal()
               insert_posting(journal, "programme_cash", "eur_cents", "debit", 100)
               insert_posting(journal, "points_issued", "points", "credit", 100)
             end) == {:check_violation, "journal_is_balanced"}
    end

    test "a journal without postings is rejected" do
      assert violation(&insert_journal/0) == {:check_violation, "journal_is_balanced"}
    end

    test "a balanced journal is accepted" do
      assert violation(fn ->
               journal = insert_journal()
               insert_posting(journal, "programme_cash", "eur_cents", "debit", 100)
               insert_posting(journal, "member_obligation", "eur_cents", "credit", 100)
             end) == nil
    end
  end

  test "balanced postings cannot be added to a committed journal", %{journal_id: journal_id} do
    assert {:restrict_violation, _} =
             violation(fn ->
               id = Ecto.UUID.dump!(journal_id)
               insert_posting(id, "programme_cash", "eur_cents", "debit", 5)
               insert_posting(id, "member_obligation", "eur_cents", "credit", 5)
             end)
  end

  test "accounts, journals and postings cannot be changed, deleted or truncated" do
    for table <- ~w(ledger_accounts ledger_journals ledger_postings),
        statement <- [
          "UPDATE #{table} SET id = id",
          "DELETE FROM #{table}",
          "TRUNCATE #{table} CASCADE"
        ] do
      assert {:restrict_violation, _} = violation(fn -> Repo.query!(statement) end)
    end
  end

  test "a posting has the unit of its account" do
    assert {:foreign_key_violation, _} =
             violation(fn ->
               insert_posting(insert_journal(), "programme_cash", "points", "debit", 100)
             end)
  end

  test "posting amounts are positive and safe, and directions are known" do
    for amount <- [0, -1, 9_007_199_254_740_992] do
      assert violation(fn ->
               insert_posting(insert_journal(), "programme_cash", "eur_cents", "debit", amount)
             end) == {:check_violation, "amount_in_range"}
    end

    assert violation(fn ->
             insert_posting(insert_journal(), "programme_cash", "eur_cents", "sideways", 1)
           end) == {:check_violation, "direction_is_known"}
  end

  test "a stored balance is never negative" do
    assert violation(fn -> Repo.query!("UPDATE ledger_account_balances SET balance = -1") end) ==
             {:check_violation, "balance_in_range"}
  end

  test "an account has the unit and owner that its type requires", %{buyer: buyer} do
    insert = "INSERT INTO ledger_accounts (id, type, unit, owner_id) VALUES (gen_random_uuid(), "

    for values <- [
          "'member_points', 'eur_cents', gen_random_uuid()",
          "'buyer_prepaid', 'eur_cents', NULL",
          "'programme_cash', 'eur_cents', gen_random_uuid()",
          "'credit_line', 'eur_cents', NULL"
        ] do
      assert violation(fn -> Repo.query!(insert <> values <> ")") end) ==
               {:check_violation, "type_has_its_unit_and_ownership"}
    end

    # A second programme account, and a second account for the same buyer.
    for values <- [
          "'programme_cash', 'eur_cents', NULL",
          "'buyer_prepaid', 'eur_cents', '#{buyer.id}'"
        ] do
      assert {:unique_violation, _} = violation(fn -> Repo.query!(insert <> values <> ")") end)
    end
  end

  # Commits the function's writes and returns the violation that prevented it, if any.
  defp violation(fun) do
    committed(fn ->
      Repo.transaction(fn -> fun.() end)
      nil
    end)
  rescue
    error in Postgrex.Error -> {error.postgres.code, error.postgres[:constraint]}
  end

  defp insert_journal do
    %{rows: [[id]]} =
      Repo.query!("""
      INSERT INTO ledger_journals (id, kind, occurred_at)
      VALUES (gen_random_uuid(), 'top_up', now()) RETURNING id
      """)

    id
  end

  defp insert_posting(journal_id, account_type, unit, direction, amount) do
    Repo.query!(
      """
      INSERT INTO ledger_postings (id, journal_id, account_id, unit, direction, amount)
      SELECT gen_random_uuid(), $1, id, $3, $4, $5 FROM ledger_accounts WHERE type = $2
      """,
      [journal_id, account_type, unit, direction, amount]
    )
  end

  defp count(table), do: committed(fn -> Repo.aggregate(table, :count) end)
end
