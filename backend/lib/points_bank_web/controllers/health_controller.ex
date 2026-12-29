defmodule PointsBankWeb.HealthController do
  use PointsBankWeb, :controller

  alias PointsBank.Health

  def show(conn, _params) do
    case Health.check() do
      :ok ->
        json(conn, %{status: "ok"})

      {:error, :database_unavailable} ->
        conn
        |> put_status(:service_unavailable)
        |> json(%{status: "unavailable", reason: "database_unavailable"})
    end
  end
end
