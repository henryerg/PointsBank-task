defmodule PointsBankWeb.AwardController do
  use PointsBankWeb, :controller

  alias PointsBank.Issuance
  alias PointsBankWeb.IdempotencyKey

  action_fallback PointsBankWeb.FallbackController

  def index(conn, %{"buyer_id" => buyer_id} = params) do
    options = [limit: parse_limit(params["limit"]), cursor: params["cursor"]]

    with {:ok, page} <- Issuance.list_awards(buyer_id, options) do
      render(conn, :index, page)
    end
  end

  def create(conn, %{"buyer_id" => buyer_id} = params) do
    award_params = %{
      membership_number: params["membership_number"],
      points: params["points"],
      idempotency_key: IdempotencyKey.from_header(conn)
    }

    with {:ok, award} <- Issuance.award_points(buyer_id, award_params) do
      conn
      |> put_status(:created)
      |> render(:show, award: award)
    end
  end

  # Query parameters are strings. Anything but an integer is left for the domain to reject.
  defp parse_limit(limit) when is_binary(limit) do
    case Integer.parse(limit) do
      {integer, ""} -> integer
      _ -> limit
    end
  end

  defp parse_limit(limit), do: limit
end
