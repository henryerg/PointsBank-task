defmodule PointsBank.Reporting do
  @moduledoc """
  Statements for buyers, and the nightly reconciliation.

  This context reads what the others recorded. It never changes a balance.
  """

  use Boundary, deps: [PointsBank.Issuance, PointsBank.Ledger, PointsBank.Repo]

  alias PointsBank.{Issuance, Ledger}
  alias PointsBank.Reporting.{Reconciliation, Statement, StatementEntry, StatementPeriod, Store}

  require Logger

  @type statement_error :: :buyer_not_found | :invalid_period | :statement_inconsistent

  @doc """
  Reads a buyer's statement for the days from `from` until right before `to`.
  """
  @spec read_statement(term(), term(), term()) ::
          {:ok, Statement.t()} | {:error, statement_error()}
  def read_statement(buyer_id, from, to) do
    with {:ok, account} <- Ledger.fetch_buyer_account(buyer_id),
         {:ok, period} <- StatementPeriod.new(from, to) do
      build_statement(account, period, Ledger.settled_until(account))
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

  defp log_reconciliation(%Reconciliation{discrepancies: []} = reconciliation) do
    Logger.info("Reconciliation #{reconciliation.id}: no discrepancies")
  end

  defp log_reconciliation(%Reconciliation{discrepancies: discrepancies} = reconciliation) do
    counts = discrepancies |> Enum.frequencies_by(& &1.rule) |> inspect()
    Logger.error("Reconciliation #{reconciliation.id}: discrepancies found: #{counts}")
  end
end
