defmodule PointsBank.Reporting.Workers.ReconciliationWorker do
  @moduledoc """
  Reconciles the ledger every night. The schedule is in `config/config.exs`.

  Discrepancies are a result, not a failure: checking again would find the same ones.
  Only a check that could not be completed is repeated, which in practice means that the
  database was unavailable. The four retries take about 1, 5, 15 and 60 minutes, so they
  outlast a restart and end long before the next night.
  """

  use Oban.Worker, queue: :reconciliation, max_attempts: 5

  alias PointsBank.Reporting

  @retry_delays_s {60, 300, 900, 3_600}

  @impl true
  def perform(_job) do
    _reconciliation = Reporting.reconcile()
    :ok
  end

  @impl true
  def backoff(%Oban.Job{attempt: attempt}),
    do: elem(@retry_delays_s, min(attempt, tuple_size(@retry_delays_s)) - 1)

  @impl true
  def timeout(_job), do: :timer.minutes(30)
end
