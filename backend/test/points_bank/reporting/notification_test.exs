defmodule PointsBank.Reporting.NotificationTest do
  use PointsBank.DataCase, async: true
  use Oban.Testing, repo: PointsBank.Repo

  import ExUnit.CaptureLog
  import Mox

  alias PointsBank.Reporting
  alias PointsBank.Reporting.MockNotifier
  alias PointsBank.Reporting.Workers.StatementNotificationWorker

  setup :verify_on_exit!

  setup do
    buyer = buyer_fixture()

    {:ok, {:finalized, statement}} =
      Reporting.finalize_statement(buyer.id, "2026-01-01", "2026-02-01")

    %{buyer: buyer, statement: statement, args: %{statement_id: statement.id}}
  end

  test "delivers once, however often the job runs",
       %{statement: statement, args: args} = context do
    expect(MockNotifier, :deliver, 1, fn notification ->
      assert notification.id == "statement-ready.#{statement.id}"
      assert notification.email == context.buyer.email
      assert notification.period == statement.period
      :ok
    end)

    assert perform_job(StatementNotificationWorker, args) == :ok
    assert perform_job(StatementNotificationWorker, args) == :ok
    assert %{status: "delivered", last_error: nil, delivered_at: %{}} = notification(statement)
  end

  test "retries temporary failures and unknown outcomes with the same identifier", context do
    test = self()

    for error <- [{:temporary, :econnrefused}, {:outcome_unknown, :timeout}] do
      expect(MockNotifier, :deliver, fn notification ->
        send(test, {:attempted, notification})
        {:error, error}
      end)

      {result, _log} =
        with_log(fn -> perform_job(StatementNotificationWorker, context.args, attempt: 1) end)

      assert result == {:error, error}
      assert %{status: "pending", last_error: last_error} = notification(context.statement)
      assert last_error == inspect(error)
    end

    expect(MockNotifier, :deliver, fn notification ->
      send(test, {:attempted, notification})
      :ok
    end)

    assert perform_job(StatementNotificationWorker, context.args, attempt: 3) == :ok

    assert_received {:attempted, same}
    assert_received {:attempted, ^same}
    assert_received {:attempted, ^same}
    assert %{status: "delivered", last_error: nil} = notification(context.statement)
  end

  test "gives up at once on a permanent failure", %{statement: statement} = context do
    expect(MockNotifier, :deliver, fn _ -> {:error, {:permanent, "550 no such user"}} end)

    log =
      capture_log(fn ->
        assert perform_job(StatementNotificationWorker, context.args) ==
                 {:cancel, "550 no such user"}
      end)

    assert log =~ statement.id
    assert %{status: "failed", last_error: last_error} = notification(statement)
    assert last_error =~ "550 no such user"
    assert_statement_intact(context)
  end

  test "gives up after the last attempt", context do
    expect(MockNotifier, :deliver, fn _ -> {:error, {:temporary, :econnrefused}} end)

    capture_log(fn ->
      assert {:error, _} =
               perform_job(StatementNotificationWorker, context.args,
                 attempt: 12,
                 max_attempts: 12
               )
    end)

    assert %{status: "failed"} = notification(context.statement)
    assert_statement_intact(context)
  end

  test "a buyer without an address cannot be notified", context do
    Repo.query!("UPDATE buyers SET email = NULL")

    capture_log(fn ->
      assert perform_job(StatementNotificationWorker, context.args) ==
               {:cancel, :no_email_address}
    end)
  end

  test "a statement that does not exist cancels the job" do
    assert perform_job(StatementNotificationWorker, %{statement_id: Ecto.UUID.generate()}) ==
             {:cancel, :statement_not_found}
  end

  test "Oban keeps a failed job and runs it again later" do
    expect(MockNotifier, :deliver, fn _ -> {:error, {:temporary, :econnrefused}} end)

    capture_log(fn ->
      assert %{failure: 1} = Oban.drain_queue(queue: :notifications)
    end)

    assert [%{state: "retryable", attempt: 1, max_attempts: 12} = job] = Repo.all(Oban.Job)
    assert DateTime.diff(job.scheduled_at, DateTime.utc_now()) in 20..40

    expect(MockNotifier, :deliver, fn _ -> :ok end)
    assert %{success: 1} = Oban.drain_queue(queue: :notifications, with_scheduled: true)
  end

  test "the delays double, stay below their limit and span about 12 hours" do
    delays =
      for attempt <- 1..11, do: StatementNotificationWorker.backoff(%Oban.Job{attempt: attempt})

    assert Enum.at(delays, 0) in 30..33
    assert Enum.at(delays, 1) in 60..66
    assert Enum.max(delays) <= 4 * 3_600 * 1.1
    assert Enum.sum(delays) in (11 * 3_600)..(14 * 3_600)
  end

  defp assert_statement_intact(%{buyer: buyer, statement: statement}) do
    assert Reporting.read_statement(buyer.id, "2026-01-01", "2026-02-01") == {:ok, statement}
  end

  defp notification(statement) do
    Repo.one!(
      from n in "statement_notifications",
        where: n.statement_id == type(^statement.id, :binary_id),
        select: map(n, [:status, :last_error, :delivered_at])
    )
  end
end
