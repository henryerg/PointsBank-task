defmodule PointsBankWeb.ContractTest do
  @moduledoc """
  Produces the responses in `frontend/src/test/contract/` from the real ledger and API.

  The frontend's tests render the same files. If this test fails, the API or its figures
  changed: update the file and run the tests of the frontend.
  """

  use PointsBankWeb.ConnCase, async: true

  @contract_directory Path.expand("../../../frontend/src/test/contract", __DIR__)
  @time "2026-02-01T08:00:00.000000Z"

  setup %{conn: conn} do
    buyer = buyer_fixture("Alpine Hotels")
    member = member_fixture("MEMBER0001")
    {:ok, top_up} = top_up(buyer, 1_000)
    backdate(top_up, ~U[2026-01-02 09:00:00.000000Z])

    # Three prices within the period. Every cost has a fraction of a cent.
    first_price = price_fixture(buyer, "0.0085")
    first = award_at(buyer, member, 101, ~U[2026-01-10 09:00:00.000000Z])
    price_fixture(buyer, "0.012345", ~U[2026-01-15 00:00:00.000000Z])
    second = award_at(buyer, member, 101, ~U[2026-01-20 09:00:00.000000Z])
    {:ok, reversal} = reverse(first, 50)
    backdate(reversal, ~U[2026-01-21 09:00:00.000000Z])
    price_fixture(buyer, "0.004", ~U[2026-01-25 00:00:00.000000Z])
    free = award_at(buyer, member, 1, ~U[2026-01-26 09:00:00.000000Z])

    names = %{
      buyer.id => "buyer-1",
      top_up.id => "top-up-1",
      first.id => "award-1",
      second.id => "award-2",
      free.id => "award-3",
      reversal.id => "reversal-1",
      first_price.id => "price-1",
      second.price_id => "price-2",
      free.price_id => "price-3"
    }

    conn = put_req_header(conn, "content-type", "application/json")
    %{conn: conn, path: "/api/v1/buyers/#{buyer.id}", first: first, buyer: buyer, names: names}
  end

  test "statement.json: a finalized statement, unchanged by a later price", context do
    %{conn: conn, path: path} = context
    period = %{from: "2026-01-01", to: "2026-02-01"}
    before = conn |> get(path <> "/statements", period) |> json_response(200)

    price_fixture(context.buyer, "9.99", ~U[2026-02-10 00:00:00.000000Z])
    later = conn |> get(path <> "/statements", period) |> json_response(200)
    assert Map.delete(later["data"], "as_of") == Map.delete(before["data"], "as_of")

    finalized =
      conn |> post(path <> "/statements", Jason.encode!(period)) |> json_response(201)

    response =
      update_in(finalized["data"], &Map.merge(&1, %{"id" => "statement-1", "as_of" => @time}))

    assert named(response, context.names) == contract("statement.json")
  end

  test "awards.json: buyers, balance and awards", context do
    %{conn: conn, path: path} = context

    responses =
      for {name, path} <- [
            {"buyers", "/api/v1/buyers"},
            {"balance", path <> "/balance"},
            {"awards", path <> "/awards"}
          ],
          into: %{},
          do: {name, conn |> get(path) |> json_response(200)}

    assert named(responses, context.names) == contract("awards.json")
  end

  test "operations.json: an award, a reversal and their refusals", context do
    %{conn: conn, path: path, first: first} = context
    awards = path <> "/awards"
    reversals = awards <> "/#{first.id}/reversals"
    award = %{membership_number: "member0001", points: 10}

    responses = %{
      "awarded" => conn |> send_as("a", awards, award) |> json_response(201) |> fixed(),
      "reversed" =>
        conn |> send_as("r", reversals, %{points: 1}) |> json_response(201) |> fixed(),
      "insufficient_balance" =>
        conn |> send_as("b", awards, %{award | points: 1_000_000}) |> json_response(422),
      "reversal_exceeds_remaining" =>
        conn |> send_as("s", reversals, %{points: 51}) |> json_response(422),
      "idempotency_conflict" =>
        conn |> send_as("a", awards, %{award | points: 11}) |> json_response(409)
    }

    assert named(responses, context.names) == contract("operations.json")
  end

  defp award_at(buyer, member, points, at),
    do: buyer |> award_fixture(member, points) |> backdate(at)

  defp send_as(conn, key, path, body),
    do: conn |> put_req_header("idempotency-key", key) |> post(path, Jason.encode!(body))

  # New records get an ID and a time that differ in every run.
  defp fixed(%{"data" => data}) do
    times = for field <- ["awarded_at", "reversed_at"], data[field], into: %{}, do: {field, @time}
    %{"data" => data |> Map.put("id", "new-1") |> Map.merge(times)}
  end

  defp named(response, names) do
    names
    |> Enum.reduce(Jason.encode!(response), fn {id, name}, json ->
      String.replace(json, id, name)
    end)
    |> Jason.decode!()
  end

  defp contract(file),
    do: @contract_directory |> Path.join(file) |> File.read!() |> Jason.decode!()
end
