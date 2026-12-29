defmodule PointsBank.Repo.Migrations.CreateStatements do
  use Ecto.Migration

  def change do
    # One immutable row per finalized statement. The entries are part of it, so none can
    # be added later.
    create table(:statements) do
      add :buyer_id, :binary_id, null: false
      add :period_from, :date, null: false
      add :period_to, :date, null: false
      add :finalized_at, :utc_datetime_usec, null: false
      add :opening_balance_cents, :bigint, null: false
      add :top_ups_cents, :bigint, null: false
      add :awards_cents, :bigint, null: false
      add :reversals_cents, :bigint, null: false
      add :closing_balance_cents, :bigint, null: false
      # Ecto omits an empty list, so the default stores it.
      add :entries, :jsonb, null: false, default: fragment("'[]'")
    end

    create unique_index(:statements, [:buyer_id, :period_from, :period_to])

    create constraint(:statements, :period_has_ended,
             check: "period_from < period_to AND period_to <= finalized_at"
           )

    create constraint(:statements, :closing_balance_follows,
             check: """
             closing_balance_cents =
               opening_balance_cents + top_ups_cents - awards_cents + reversals_cents
             """
           )

    execute(
      """
      CREATE TRIGGER statements_append_only
        BEFORE UPDATE OR DELETE OR TRUNCATE ON statements
        FOR EACH STATEMENT EXECUTE FUNCTION reject_change()
      """,
      "DROP TRIGGER statements_append_only ON statements"
    )

    # Kept apart from the statement because it changes.
    create table(:statement_notifications, primary_key: false) do
      add :statement_id, references(:statements), primary_key: true
      add :status, :text, null: false
      add :last_error, :text
      add :delivered_at, :utc_datetime_usec

      timestamps()
    end

    create constraint(:statement_notifications, :status_is_known,
             check: """
             status IN ('pending', 'delivered', 'failed')
             AND (status = 'delivered') = (delivered_at IS NOT NULL)
             """
           )
  end
end
