defmodule PointsBank.Health do
  @moduledoc """
  Reports whether the system can serve requests, which requires its database.
  """

  alias PointsBank.Repo

  @query_timeout_ms 2_000

  @spec check() :: :ok | {:error, :database_unavailable}
  def check do
    case Repo.query("SELECT 1", [], timeout: @query_timeout_ms, log: false) do
      {:ok, _result} -> :ok
      {:error, _reason} -> {:error, :database_unavailable}
    end
  end
end
