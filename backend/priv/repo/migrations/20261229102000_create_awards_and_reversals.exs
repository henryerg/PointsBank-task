defmodule PointsBank.Repo.Migrations.CreateAwardsAndReversals do
  use Ecto.Migration

  # Points, costs and refunds are not stored here: they are the postings of the
  # journal. IDs of other contexts' records have no foreign keys.
  def change do
    create table(:awards) do
      add :buyer_id, :binary_id, null: false
      add :member_id, :binary_id, null: false
      add :journal_id, :binary_id, null: false
      add :price_id, :binary_id, null: false
      add :eur_per_point, :numeric, precision: 12, scale: 8, null: false
      # Equals the journal's occurred_at. Kept here to sort and page a buyer's awards.
      add :awarded_at, :utc_datetime_usec, null: false
    end

    create unique_index(:awards, [:journal_id])
    create index(:awards, [:buyer_id, :awarded_at, :id])

    create table(:reversals) do
      add :award_id, references(:awards), null: false
      add :journal_id, :binary_id, null: false
    end

    create unique_index(:reversals, [:journal_id])
    create index(:reversals, [:award_id])

    for table <- ~w(awards reversals) do
      execute(
        """
        CREATE TRIGGER #{table}_append_only
          BEFORE UPDATE OR DELETE OR TRUNCATE ON #{table}
          FOR EACH STATEMENT EXECUTE FUNCTION reject_change()
        """,
        "DROP TRIGGER #{table}_append_only ON #{table}"
      )
    end
  end
end
