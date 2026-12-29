defmodule PointsBankWeb.BalanceControllersTest do
  use PointsBankWeb.ConnCase, async: true

  alias PointsBank.Ledger

  test "shows a buyer's prepaid balance", %{conn: conn} do
    buyer = buyer_fixture()
    {:ok, _top_up} = Ledger.top_up(buyer.id, 10_000)

    assert conn |> get(~p"/api/v1/buyers/#{buyer.id}/balance") |> json_response(200) == %{
             "data" => %{"buyer_id" => buyer.id, "currency" => "EUR", "balance_cents" => 10_000}
           }
  end

  test "shows a member's points balance", %{conn: conn} do
    [buyer, member] = [buyer_fixture(), member_fixture("AB123456")]
    {:ok, _top_up} = Ledger.top_up(buyer.id, 1_000)
    {:ok, _journal} = post_award(buyer, member, 85, 100)

    assert conn |> get(~p"/api/v1/members/ab123456/balance") |> json_response(200) == %{
             "data" => %{"membership_number" => "AB123456", "balance_points" => 100}
           }
  end

  test "reports an unknown buyer or member", %{conn: conn} do
    for {path, code} <- [
          {~p"/api/v1/buyers/#{Ecto.UUID.generate()}/balance", "buyer_not_found"},
          {~p"/api/v1/buyers/not-a-uuid/balance", "buyer_not_found"},
          {~p"/api/v1/members/ZZ999999/balance", "member_not_found"},
          {~p"/api/v1/members/x/balance", "member_not_found"}
        ] do
      assert %{"error" => %{"code" => ^code}} = conn |> get(path) |> json_response(404)
    end
  end
end
