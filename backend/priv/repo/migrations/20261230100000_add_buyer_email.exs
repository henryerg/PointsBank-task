defmodule PointsBank.Repo.Migrations.AddBuyerEmail do
  use Ecto.Migration

  # Null only for buyers registered before this migration.
  def change do
    alter table(:buyers) do
      add :email, :text
    end
  end
end
