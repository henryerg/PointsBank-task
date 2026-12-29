defmodule PointsBankWeb.TopUpControllerTest do
  use PointsBankWeb.ConnCase, async: true

  test "records the top-up and returns the resulting balance", %{conn: conn} do
    buyer = buyer_fixture()
    path = ~p"/api/v1/buyers/#{buyer.id}/top-ups"

    assert %{"data" => %{"balance_cents" => 10_000}} =
             conn |> post_json(path, %{amount_cents: 10_000}) |> json_response(201)

    assert %{"data" => data} =
             conn |> post_json(path, %{amount_cents: 500}) |> json_response(201)

    assert %{"amount_cents" => 500, "balance_cents" => 10_500, "currency" => "EUR"} = data
    assert data["buyer_id"] == buyer.id
    assert {:ok, _id} = Ecto.UUID.cast(data["id"])
    assert {:ok, _time, 0} = DateTime.from_iso8601(data["occurred_at"])
  end

  test "rejects an invalid or missing amount", %{conn: conn} do
    path = ~p"/api/v1/buyers/#{buyer_fixture().id}/top-ups"

    for body <- [%{}, %{amount_cents: 0}, %{amount_cents: "100"}, %{amount_cents: 1.5}] do
      assert %{"error" => %{"code" => "invalid_amount", "message" => message}} =
               conn |> post_json(path, body) |> json_response(422)

      assert message =~ "amount_cents"
    end
  end

  test "rejects an amount that would exceed the maximum balance", %{conn: conn} do
    path = ~p"/api/v1/buyers/#{buyer_fixture().id}/top-ups"
    conn |> post_json(path, %{amount_cents: 9_007_199_254_740_991}) |> json_response(201)

    assert %{"error" => %{"code" => "balance_limit_exceeded"}} =
             conn |> post_json(path, %{amount_cents: 1}) |> json_response(422)
  end

  test "reports an unknown buyer", %{conn: conn} do
    for id <- [Ecto.UUID.generate(), "not-a-uuid"] do
      assert %{"error" => %{"code" => "buyer_not_found"}} =
               conn
               |> post_json(~p"/api/v1/buyers/#{id}/top-ups", %{amount_cents: 100})
               |> json_response(404)
    end
  end

  test "reports malformed JSON in the same error format", %{conn: conn} do
    {400, _headers, body} =
      assert_error_sent 400, fn ->
        conn
        |> put_req_header("content-type", "application/json")
        |> post(~p"/api/v1/buyers/#{Ecto.UUID.generate()}/top-ups", "{not json")
      end

    assert %{"error" => %{"code" => "bad_request"}} = Jason.decode!(body)
  end

  defp post_json(conn, path, body) do
    conn
    |> put_req_header("content-type", "application/json")
    |> put_req_header("idempotency-key", unique_key())
    |> post(path, Jason.encode!(body))
  end
end
