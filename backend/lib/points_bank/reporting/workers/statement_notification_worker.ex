defmodule PointsBank.Reporting.Workers.StatementNotificationWorker do
  @moduledoc """
  Tells a buyer that a statement is ready.

  | Outcome | What happens |
  |---|---|
  | Delivered | Recorded. Running the job again sends nothing |
  | `temporary` | Retried |
  | `outcome_unknown` | Retried. A second email does less harm than none |
  | `permanent` | Cancelled at once and recorded as failed |
  | Attempts used up | Discarded and recorded as failed |

  The delay doubles from 30 seconds to at most 4 hours. The 12 attempts span about 12
  hours, which covers a provider's outage without mailing about it days later.
  """

  use Oban.Worker, queue: :notifications, max_attempts: 12

  alias PointsBank.Reporting

  @first_delay_s 30
  @max_delay_s 4 * 3_600

  @impl true
  def perform(%Oban.Job{args: %{"statement_id" => statement_id}} = job) do
    last_attempt? = job.attempt >= job.max_attempts

    case Reporting.notify_statement_ready(statement_id, last_attempt?) do
      :ok -> :ok
      {:error, {:permanent, reason}} -> {:cancel, reason}
      {:error, error} -> {:error, error}
    end
  end

  # Up to a tenth is added at random, so that jobs that failed together spread out.
  @impl true
  def backoff(%Oban.Job{attempt: attempt}) do
    delay = min(@first_delay_s * 2 ** (attempt - 1), @max_delay_s)
    delay + :rand.uniform(div(delay, 10))
  end

  # A safety net. The adapter has a shorter limit of its own.
  @impl true
  def timeout(_job), do: :timer.minutes(2)
end
