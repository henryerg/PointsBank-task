defmodule PointsBank.Application do
  @moduledoc false

  use Application
  use Boundary, top_level?: true, deps: [PointsBank.Repo, PointsBankWeb]

  @impl true
  def start(_type, _args) do
    children = [
      PointsBank.Repo,
      {Oban, Application.fetch_env!(:points_bank, Oban)},
      PointsBankWeb.Endpoint
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: PointsBank.Supervisor)
  end

  @impl true
  def config_change(changed, _new, removed) do
    PointsBankWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
