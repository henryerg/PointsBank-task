defmodule PointsBankWeb.StatementController do
  use PointsBankWeb, :controller

  alias PointsBank.Reporting

  action_fallback PointsBankWeb.FallbackController

  def show(conn, %{"buyer_id" => buyer_id} = params) do
    with {:ok, statement} <- Reporting.read_statement(buyer_id, params["from"], params["to"]) do
      render(conn, :show, statement: statement)
    end
  end

  def create(conn, %{"buyer_id" => buyer_id} = params) do
    with {:ok, {outcome, statement}} <-
           Reporting.finalize_statement(buyer_id, params["from"], params["to"]) do
      conn
      |> put_status(if outcome == :finalized, do: :created, else: :ok)
      |> render(:show, statement: statement)
    end
  end
end
