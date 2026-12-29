defmodule PointsBank.Reporting.Store do
  @moduledoc """
  Reads and writes statements, their notifications and reconciliations. It holds no
  business rules.
  """

  import Ecto.Query

  alias PointsBank.Repo

  alias PointsBank.Reporting.{
    Reconciliation,
    Statement,
    StatementEntry,
    StatementPeriod,
    StatementTotals
  }

  alias PointsBank.Reporting.Schemas.{NotificationRecord, ReconciliationRecord, StatementRecord}

  @total_fields StatementTotals.__struct__() |> Map.from_struct() |> Map.keys()

  @spec find_statement(Ecto.UUID.t(), StatementPeriod.t()) :: Statement.t() | nil
  def find_statement(buyer_id, period) do
    StatementRecord
    |> Repo.get_by(buyer_id: buyer_id, period_from: period.from, period_to: period.to)
    |> to_statement()
  end

  @spec get_statement(Ecto.UUID.t()) :: Statement.t() | nil
  def get_statement(id), do: StatementRecord |> Repo.get(id) |> to_statement()

  @doc "Stores a finalized statement and the pending notification that belongs to it."
  @spec insert_statement(Statement.t()) :: :ok
  def insert_statement(%Statement{status: :finalized} = statement) do
    Repo.insert!(
      struct!(
        %StatementRecord{
          id: statement.id,
          buyer_id: statement.buyer_id,
          period_from: statement.period.from,
          period_to: statement.period.to,
          finalized_at: statement.as_of,
          entries: Enum.map(statement.entries, &convert(&1, StatementRecord.Entry))
        },
        Map.from_struct(statement.totals)
      )
    )

    Repo.insert!(%NotificationRecord{statement_id: statement.id, status: :pending})
    :ok
  end

  @spec notification_status(Ecto.UUID.t()) :: :pending | :delivered | :failed | nil
  def notification_status(statement_id) do
    Repo.one(
      from notification in NotificationRecord,
        where: notification.statement_id == ^statement_id,
        select: notification.status
    )
  end

  @spec update_notification(Ecto.UUID.t(), keyword()) :: :ok
  def update_notification(statement_id, changes) do
    {1, _} =
      NotificationRecord
      |> where(statement_id: ^statement_id)
      |> Repo.update_all(set: [updated_at: DateTime.utc_now()] ++ changes)

    :ok
  end

  @spec insert_reconciliation(map()) :: Reconciliation.t()
  def insert_reconciliation(report) do
    ReconciliationRecord
    |> struct!(%{
      report
      | discrepancies:
          Enum.map(report.discrepancies, &struct!(ReconciliationRecord.Discrepancy, &1))
    })
    |> struct!(discrepancy_count: length(report.discrepancies))
    |> Repo.insert!()
    |> to_reconciliation()
  end

  @spec latest_reconciliation() :: Reconciliation.t() | nil
  def latest_reconciliation do
    ReconciliationRecord
    |> order_by(desc: :checked_at)
    |> limit(1)
    |> Repo.one()
    |> to_reconciliation()
  end

  defp to_statement(nil), do: nil

  defp to_statement(record) do
    %Statement{
      id: record.id,
      buyer_id: record.buyer_id,
      period: %StatementPeriod{from: record.period_from, to: record.period_to},
      status: :finalized,
      as_of: record.finalized_at,
      totals: struct!(StatementTotals, Map.take(record, @total_fields)),
      entries: Enum.map(record.entries, &convert(&1, StatementEntry))
    }
  end

  defp to_reconciliation(nil), do: nil

  defp to_reconciliation(record) do
    %Reconciliation{
      id: record.id,
      checked_at: record.checked_at,
      journal_count: record.journal_count,
      account_count: record.account_count,
      discrepancies: Enum.map(record.discrepancies, &Map.from_struct/1)
    }
  end

  # An entry has the same fields in the domain and in the document.
  defp convert(entry, struct), do: struct!(struct, Map.from_struct(entry))
end
