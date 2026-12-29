defmodule PointsBank.Repo.Migrations.CreateMembers do
  use Ecto.Migration

  def change do
    create table(:members) do
      add :membership_number, :text, null: false

      timestamps(updated_at: false)
    end

    create unique_index(:members, [:membership_number])
  end
end
