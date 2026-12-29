defmodule PointsBank.Reporting.Store do
  @moduledoc """
  Reads and writes reconciliations. It holds no business rules.
  """

  import Ecto.Query

  alias PointsBank.Repo
  alias PointsBank.Reporting.Reconciliation
  alias PointsBank.Reporting.Schemas.ReconciliationRecord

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
end
