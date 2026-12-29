defmodule PointsBank.Repo.Migrations.DateReversals do
  use Ecto.Migration

  # Equals the journal's occurred_at, like awards.awarded_at. A reversal that refunds
  # nothing has no posting on the buyer's account, so the ledger cannot list it by buyer.
  def up do
    alter table(:reversals) do
      add :reversed_at, :utc_datetime_usec
    end

    execute "ALTER TABLE reversals DISABLE TRIGGER reversals_append_only"

    execute """
    UPDATE reversals SET reversed_at = journal.occurred_at
    FROM ledger_journals journal WHERE journal.id = reversals.journal_id
    """

    execute "ALTER TABLE reversals ENABLE TRIGGER reversals_append_only"
    execute "ALTER TABLE reversals ALTER COLUMN reversed_at SET NOT NULL"

    create index(:reversals, [:reversed_at])
  end

  def down do
    alter table(:reversals) do
      remove :reversed_at
    end
  end
end
