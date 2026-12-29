defmodule PointsBankWeb.StatementController do
  use PointsBankWeb, :controller

  alias PointsBank.Reporting

  action_fallback PointsBankWeb.FallbackController

  def show(conn, %{"buyer_id" => buyer_id} = params) do
    with {:ok, statement} <- Reporting.read_statement(buyer_id, params["from"], params["to"]) do
      render(conn, :show, statement: statement)
    end
  end
end
