defmodule PointsBank.Reporting do
  @moduledoc """
  Statements for buyers, the notifications about them, and the nightly reconciliation.

  This context reads what the others recorded. It never changes a balance.
  """

  use Boundary,
    deps: [PointsBank.Issuance, PointsBank.Ledger, PointsBank.Partners, PointsBank.Repo]

  alias PointsBank.{Issuance, Ledger, Partners, Repo}

  alias PointsBank.Reporting.{
    Notifier,
    Reconciliation,
    Statement,
    StatementEntry,
    StatementPeriod,
    StatementReady,
    Store
  }

  alias PointsBank.Reporting.Workers.StatementNotificationWorker

  require Logger

  @type statement_error :: :buyer_not_found | :invalid_period | :statement_inconsistent

  @doc """
  Reads a buyer's statement for the days from `from` until right before `to`.

  It returns the finalized statement if there is one. Otherwise it reads the ledger,
  stores nothing and notifies nobody.
  """
  @spec read_statement(term(), term(), term()) ::
          {:ok, Statement.t()} | {:error, statement_error()}
  def read_statement(buyer_id, from, to) do
    with {:ok, account} <- Ledger.fetch_buyer_account(buyer_id),
         {:ok, period} <- StatementPeriod.new(from, to) do
      case Store.find_statement(account.owner_id, period) do
        nil -> build_statement(account, period, Ledger.settled_until(account))
        statement -> {:ok, statement}
      end
    end
  end

  @doc """
  Stores the statement of a closed period permanently and schedules its notification.

  Both happen in one transaction. If the statement was finalized before, it is returned as
  `:already_finalized` and nobody is notified again.
  """
  @spec finalize_statement(term(), term(), term()) ::
          {:ok, {:finalized | :already_finalized, Statement.t()}}
          | {:error, statement_error() | :period_not_closed}
  def finalize_statement(buyer_id, from, to) do
    with {:ok, account} <- Ledger.fetch_buyer_account(buyer_id),
         {:ok, period} <- StatementPeriod.new(from, to) do
      Repo.transact(fn ->
        # Waits for the buyer's journals in progress and for another finalization.
        locked = Ledger.lock_accounts([account])

        case Store.find_statement(account.owner_id, period) do
          nil -> create_statement(account, period, locked)
          statement -> {:ok, {:already_finalized, statement}}
        end
      end)
    end
  end

  @doc """
  Sends the notification of a finalized statement, unless it was already delivered.

  No transaction is open while the notifier is called. If the process stops between the
  delivery and its record, the next attempt delivers again.
  """
  @spec notify_statement_ready(Ecto.UUID.t(), boolean()) :: :ok | {:error, Notifier.error()}
  def notify_statement_ready(statement_id, last_attempt?) do
    case Store.notification_status(statement_id) do
      :delivered -> :ok
      nil -> {:error, {:permanent, :statement_not_found}}
      _pending_or_failed -> statement_id |> deliver() |> record(statement_id, last_attempt?)
    end
  end

  @doc """
  Checks the whole ledger and records the result. It repairs nothing.

  It cannot be called inside a transaction, because it needs a snapshot of its own.
  """
  @spec reconcile() :: Reconciliation.t()
  def reconcile do
    reconciliation = Store.insert_reconciliation(Ledger.check_integrity())
    log_reconciliation(reconciliation)
    reconciliation
  end

  @doc "The result of the most recent reconciliation."
  @spec latest_reconciliation() :: Reconciliation.t() | nil
  def latest_reconciliation, do: Store.latest_reconciliation()

  defp create_statement(account, period, locked) do
    with {:ok, draft} <- build_statement(account, period, locked.locked_at),
         {:ok, statement} <- Statement.finalize(draft, Ecto.UUID.generate()) do
      :ok = Ledger.close_until(account, StatementPeriod.ends_at(period), locked)
      :ok = Store.insert_statement(statement)
      %{statement_id: statement.id} |> StatementNotificationWorker.new() |> Oban.insert!()

      {:ok, {:finalized, statement}}
    end
  end

  # `as_of` is a moment before which the buyer's journals can no longer change. Nothing
  # later is read, so the balances and the entries agree although they are read separately.
  defp build_statement(account, period, as_of) do
    from = Enum.min([StatementPeriod.starts_at(period), as_of], DateTime)
    to = Enum.min([StatementPeriod.ends_at(period), as_of], DateTime)

    figures = %{
      opening_balance_cents: Ledger.balance_before(account, from),
      closing_balance_cents: Ledger.balance_before(account, to),
      entries: list_entries(account, from, to)
    }

    with {:error, :statement_inconsistent} = error <-
           Statement.new(account.owner_id, period, as_of, figures) do
      Logger.error(
        "Statement of buyer #{account.owner_id} for #{period.from} to #{period.to} " <>
          "does not agree with the ledger"
      )

      error
    end
  end

  # Awards and reversals come from Issuance, because those of zero cents have no posting
  # on the buyer's account.
  defp list_entries(account, from, to) do
    top_ups = Ledger.list_top_ups(account, from, to)
    activity = Issuance.list_activity(account.owner_id, from, to)

    Enum.map(top_ups, &top_up_entry/1) ++
      Enum.map(activity.awards, &award_entry/1) ++
      Enum.map(activity.reversals, fn {reversal, award} -> reversal_entry(reversal, award) end)
  end

  defp top_up_entry(top_up) do
    %StatementEntry{
      id: top_up.id,
      type: :top_up,
      occurred_at: top_up.occurred_at,
      amount_cents: top_up.amount_cents
    }
  end

  defp award_entry(award) do
    %StatementEntry{
      id: award.id,
      type: :award,
      occurred_at: award.awarded_at,
      amount_cents: award.cost_cents,
      award_id: award.id,
      membership_number: award.membership_number,
      points: award.points,
      eur_per_point: award.eur_per_point
    }
  end

  defp reversal_entry(reversal, award) do
    %StatementEntry{
      id: reversal.id,
      type: :reversal,
      occurred_at: reversal.reversed_at,
      amount_cents: reversal.refund_cents,
      award_id: award.id,
      membership_number: award.membership_number,
      points: reversal.points,
      eur_per_point: award.eur_per_point
    }
  end

  defp deliver(statement_id) do
    statement = Store.get_statement(statement_id)

    with {:ok, buyer} <- Partners.fetch_buyer(statement.buyer_id),
         {:ok, notification} <- StatementReady.new(statement, buyer) do
      notifier().deliver(notification)
    else
      {:error, reason} -> {:error, {:permanent, reason}}
    end
  end

  defp notifier, do: Application.fetch_env!(:points_bank, Notifier)

  defp record(:ok, statement_id, _last_attempt?) do
    changes = [status: :delivered, delivered_at: DateTime.utc_now(), last_error: nil]
    Store.update_notification(statement_id, changes)
  end

  defp record({:error, {kind, _reason} = error} = result, statement_id, last_attempt?) do
    if kind == :permanent or last_attempt? do
      Logger.error("Statement #{statement_id}: notification failed: #{inspect(error)}")
      Store.update_notification(statement_id, status: :failed, last_error: inspect(error))
    else
      Logger.warning("Statement #{statement_id}: notification delayed: #{inspect(error)}")
      Store.update_notification(statement_id, last_error: inspect(error))
    end

    result
  end

  defp log_reconciliation(%Reconciliation{discrepancies: []} = reconciliation) do
    Logger.info("Reconciliation #{reconciliation.id}: no discrepancies")
  end

  defp log_reconciliation(%Reconciliation{discrepancies: discrepancies} = reconciliation) do
    counts = discrepancies |> Enum.frequencies_by(& &1.rule) |> inspect()
    Logger.error("Reconciliation #{reconciliation.id}: discrepancies found: #{counts}")
  end
end
