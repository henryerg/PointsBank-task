defmodule PointsBankWeb.BuyerBalanceController do
  use PointsBankWeb, :controller

  alias PointsBank.Ledger

  action_fallback PointsBankWeb.FallbackController

  def show(conn, %{"buyer_id" => buyer_id}) do
    with {:ok, balance_cents} <- Ledger.prepaid_balance(buyer_id) do
      json(conn, %{data: %{buyer_id: buyer_id, currency: "EUR", balance_cents: balance_cents}})
    end
  end
end
