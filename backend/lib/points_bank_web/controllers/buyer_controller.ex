defmodule PointsBankWeb.BuyerController do
  use PointsBankWeb, :controller

  alias PointsBank.Partners

  def index(conn, _params) do
    json(conn, %{
      data: for(buyer <- Partners.list_buyers(), do: %{id: buyer.id, name: buyer.name})
    })
  end
end
