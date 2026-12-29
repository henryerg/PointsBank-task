defmodule PointsBankWeb.BuyerControllerTest do
  use PointsBankWeb.ConnCase, async: true

  test "lists the ID and name of every buyer, sorted by name", %{conn: conn} do
    assert conn |> get(~p"/api/v1/buyers") |> json_response(200) == %{"data" => []}

    city = buyer_fixture("City Retail")
    alpine = buyer_fixture("Alpine Hotels")

    assert conn |> get(~p"/api/v1/buyers") |> json_response(200) == %{
             "data" => [
               %{"id" => alpine.id, "name" => "Alpine Hotels"},
               %{"id" => city.id, "name" => "City Retail"}
             ]
           }
  end
end
