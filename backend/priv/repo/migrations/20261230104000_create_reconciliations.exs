defmodule PointsBank.Repo.Migrations.CreateReconciliations do
  use Ecto.Migration

  def change do
    create table(:reconciliations) do
      # The moment of the database snapshot that was checked.
      add :checked_at, :utc_datetime_usec, null: false
      add :journal_count, :bigint, null: false
      add :account_count, :bigint, null: false
      add :discrepancy_count, :bigint, null: false
      # Ecto omits an empty list, so the default stores it.
      add :discrepancies, :jsonb, null: false, default: fragment("'[]'")
    end

    create index(:reconciliations, [:checked_at])
  end
end
