defmodule PointsBank.Reporting.ReconciliationTest do
  @moduledoc """
  Damages committed data on purpose, with the protection of PostgreSQL switched off.
  """

  use PointsBank.CommittedCase, async: false
  use Oban.Testing, repo: PointsBank.Repo

  import ExUnit.CaptureLog

  alias PointsBank.{Ledger, Reporting}
  alias PointsBank.Reporting.Workers.ReconciliationWorker

  setup do
    committed(fn ->
      buyer = funded_buyer_fixture("0.0085", 1_000)
      member = member_fixture()
      award = award_fixture(buyer, member, 101)
      {:ok, _} = reverse(award, 50)
      {:ok, buyer_account} = Ledger.fetch_buyer_account(buyer.id)
      {:ok, member_account} = Ledger.fetch_member_account(member.id)

      %{buyer: buyer, award: award, buyer_account: buyer_account, member_account: member_account}
    end)
  end

  test "a correct ledger has no discrepancies, and the result is recorded" do
    assert run_job() == :ok

    assert %{discrepancies: [], journal_count: 3, account_count: 5} = result = latest()
    assert DateTime.diff(DateTime.utc_now(), result.checked_at) in 0..60
  end

  test "reports a stored balance that drifted, and does not repair it", context do
    change_balance(context.buyer_account, 7)

    log = capture_log(fn -> assert run_job() == :ok end)
    assert log =~ "stored_balance_differs"

    assert [discrepancy] = latest().discrepancies

    assert discrepancy == %{
             rule: "stored_balance_differs",
             journal_id: nil,
             account_id: context.buyer_account.id,
             account_type: "buyer_prepaid",
             owner_id: context.buyer.id,
             unit: "eur_cents",
             expected: 957,
             actual: 964
           }

    assert committed(fn -> Ledger.prepaid_balance(context.buyer.id) end) == {:ok, 964}
  end

  test "reports a missing stored balance", context do
    committed(fn ->
      Repo.query!("DELETE FROM ledger_account_balances WHERE account_id = $1", [
        Ecto.UUID.dump!(context.member_account.id)
      ])
    end)

    assert [%{rule: "stored_balance_differs", expected: 51, actual: nil}] = reconcile()
  end

  test "reports a journal that is not balanced, and its consequences", context do
    damage(
      """
      UPDATE ledger_postings SET amount = amount + 3
      WHERE journal_id = $1 AND unit = 'eur_cents' AND direction = 'credit'
      """,
      context.award.journal_id
    )

    journal_id = context.award.journal_id

    assert [
             %{
               rule: "unbalanced_journal",
               journal_id: ^journal_id,
               unit: "eur_cents",
               expected: 86,
               actual: 89
             },
             %{
               rule: "liabilities_differ_from_assets",
               unit: "eur_cents",
               expected: 1_000,
               actual: 1_003
             }
           ] = reconcile()
  end

  test "reports a journal without postings", context do
    damage("DELETE FROM ledger_postings WHERE journal_id = $1", context.award.journal_id)

    assert %{journal_id: journal_id} =
             Enum.find(reconcile(), &(&1.rule == "journal_without_postings"))

    assert journal_id == context.award.journal_id
  end

  test "reports a negative balance", context do
    # The award becomes larger than the balance, on both sides.
    damage(
      "UPDATE ledger_postings SET amount = 5000 WHERE journal_id = $1 AND unit = 'eur_cents'",
      context.award.journal_id
    )

    assert %{expected: 0, actual: -3_957, owner_id: owner_id} =
             Enum.find(reconcile(), &(&1.rule == "negative_balance"))

    assert owner_id == context.buyer.id
  end

  test "reports reversals that exceed their award in points or in cost", context do
    damage(
      """
      UPDATE ledger_postings SET amount = CASE unit WHEN 'points' THEN 102 ELSE 87 END
      WHERE journal_id = (SELECT id FROM ledger_journals WHERE reverses_journal_id = $1)
      """,
      context.award.journal_id
    )

    journal_id = context.award.journal_id

    assert [
             %{journal_id: ^journal_id, unit: "eur_cents", expected: 86, actual: 87},
             %{journal_id: ^journal_id, unit: "points", expected: 101, actual: 102}
           ] = Enum.filter(reconcile(), &(&1.rule == "reversed_more_than_awarded"))
  end

  test "a check that cannot be completed is retried, a few times, within the night" do
    delays = for attempt <- 1..4, do: ReconciliationWorker.backoff(%Oban.Job{attempt: attempt})

    assert delays == [60, 300, 900, 3_600]
    assert %{changes: %{max_attempts: 5}} = ReconciliationWorker.new(%{})
  end

  test "a database failure makes the job fail, so that Oban retries it" do
    committed(fn ->
      Repo.query!("ALTER TABLE ledger_postings RENAME TO ledger_postings_unavailable")
    end)

    on_exit(fn ->
      committed(fn ->
        Repo.query!("ALTER TABLE IF EXISTS ledger_postings_unavailable RENAME TO ledger_postings")
      end)
    end)

    failure =
      committed(fn ->
        {:ok, job} = Oban.insert(ReconciliationWorker.new(%{}))
        capture_log(fn -> Oban.drain_queue(queue: :reconciliation) end)
        Repo.reload!(job)
      end)

    assert failure.state == "retryable"
    assert latest() == nil
  end

  test "the job is scheduled every night" do
    crontab = Application.fetch_env!(:points_bank, Oban)[:cron][:crontab]
    assert {"0 2 * * *", ReconciliationWorker} in crontab
  end

  defp run_job, do: committed(fn -> perform_job(ReconciliationWorker, %{}) end)
  defp latest, do: committed(&Reporting.latest_reconciliation/0)

  defp reconcile do
    {result, _log} = with_log(fn -> committed(fn -> Reporting.reconcile().discrepancies end) end)
    result
  end

  defp change_balance(account, cents) do
    committed(fn ->
      Repo.query!(
        "UPDATE ledger_account_balances SET balance = balance + $1 WHERE account_id = $2",
        [
          cents,
          Ecto.UUID.dump!(account.id)
        ]
      )
    end)
  end

  defp damage(sql, id) do
    committed(fn -> without_triggers(fn -> Repo.query!(sql, [Ecto.UUID.dump!(id)]) end) end)
  end
end
