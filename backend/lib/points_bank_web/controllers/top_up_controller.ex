defmodule PointsBankWeb.TopUpController do
  use PointsBankWeb, :controller

  alias PointsBank.Ledger
  alias PointsBankWeb.IdempotencyKey

  action_fallback PointsBankWeb.FallbackController

  def create(conn, %{"buyer_id" => buyer_id} = params) do
    idempotency_key = IdempotencyKey.from_header(conn)

    with {:ok, top_up} <- Ledger.top_up(buyer_id, params["amount_cents"], idempotency_key) do
      conn
      |> put_status(:created)
      |> json(%{
        data: %{
          id: top_up.id,
          buyer_id: top_up.buyer_id,
          currency: "EUR",
          amount_cents: top_up.amount_cents,
          balance_cents: top_up.balance_cents,
          occurred_at: top_up.occurred_at
        }
      })
    end
  end
end
