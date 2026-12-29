defmodule PointsBankWeb.ReversalController do
  use PointsBankWeb, :controller

  alias PointsBank.Issuance
  alias PointsBankWeb.IdempotencyKey

  action_fallback PointsBankWeb.FallbackController

  def create(conn, %{"buyer_id" => buyer_id, "award_id" => award_id} = params) do
    reversal_params = %{
      points: params["points"],
      idempotency_key: IdempotencyKey.from_header(conn)
    }

    with {:ok, reversal} <- Issuance.reverse_award(buyer_id, award_id, reversal_params) do
      conn
      |> put_status(:created)
      |> render(:show, reversal: reversal)
    end
  end
end
