defmodule PointsBank.Repo.Migrations.AddObanJobs do
  use Ecto.Migration

  # Pinned so that upgrading Oban requires an explicit new migration.
  def up, do: Oban.Migrations.up(version: 14)
  def down, do: Oban.Migrations.down(version: 1)
end
