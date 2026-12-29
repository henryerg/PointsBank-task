defmodule PointsBank.Repo.Migrations.CreateIdempotencyKeys do
  use Ecto.Migration

  def change do
    create table(:idempotency_keys, primary_key: false) do
      add :buyer_id, :binary_id, primary_key: true
      add :operation, :text, primary_key: true
      add :key, :text, primary_key: true
      add :fingerprint, :binary, null: false
      # The top-up, award or reversal that the request created.
      add :resource_id, :binary_id, null: false

      timestamps(updated_at: false, default: fragment("now()"))
    end

    execute(
      """
      CREATE TRIGGER idempotency_keys_append_only
        BEFORE UPDATE OR DELETE OR TRUNCATE ON idempotency_keys
        FOR EACH STATEMENT EXECUTE FUNCTION reject_change()
      """,
      "DROP TRIGGER idempotency_keys_append_only ON idempotency_keys"
    )
  end
end
