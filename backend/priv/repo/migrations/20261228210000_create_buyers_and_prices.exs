defmodule PointsBank.Repo.Migrations.CreateBuyersAndPrices do
  use Ecto.Migration

  def change do
    create table(:buyers) do
      add :name, :text, null: false

      timestamps(updated_at: false)
    end

    create table(:buyer_prices) do
      add :buyer_id, references(:buyers), null: false
      add :eur_per_point, :numeric, precision: 12, scale: 8, null: false
      add :effective_from, :utc_datetime_usec, null: false

      timestamps(updated_at: false)
    end

    create constraint(:buyer_prices, :eur_per_point_positive, check: "eur_per_point > 0")

    # Rejects two prices for the same moment and serves the price-in-force lookup.
    create unique_index(:buyer_prices, [:buyer_id, :effective_from])

    execute(
      """
      CREATE FUNCTION reject_change() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        RAISE EXCEPTION '% is append-only: % rejected', TG_TABLE_NAME, TG_OP
          USING ERRCODE = 'restrict_violation';
      END
      $$
      """,
      "DROP FUNCTION reject_change()"
    )

    execute(
      """
      CREATE TRIGGER buyer_prices_append_only
        BEFORE UPDATE OR DELETE OR TRUNCATE ON buyer_prices
        FOR EACH STATEMENT EXECUTE FUNCTION reject_change()
      """,
      "DROP TRIGGER buyer_prices_append_only ON buyer_prices"
    )
  end
end
