defmodule PointsBankWeb.MemberBalanceController do
  use PointsBankWeb, :controller

  alias PointsBank.{Ledger, Membership}

  action_fallback PointsBankWeb.FallbackController

  def show(conn, %{"membership_number" => membership_number}) do
    with {:ok, member} <- Membership.resolve(membership_number),
         {:ok, points} <- Ledger.points_balance(member.id) do
      json(conn, %{data: %{membership_number: member.membership_number, balance_points: points}})
    end
  end
end
