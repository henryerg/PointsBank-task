defmodule PointsBank.Release do
  @moduledoc """
  Database tasks for the production release, where Mix is not available.

      bin/points_bank eval "PointsBank.Release.migrate()"
  """

  use Boundary, top_level?: true, deps: [PointsBank.Repo]

  @app :points_bank

  @spec migrate() :: :ok
  def migrate do
    Application.ensure_loaded(@app)

    for repo <- Application.fetch_env!(@app, :ecto_repos) do
      {:ok, _versions, _apps} =
        Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end

    :ok
  end
end
