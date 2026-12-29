defmodule PointsBankWeb.AwardControllerTest do
  use PointsBankWeb.ConnCase, async: true

  setup %{conn: conn} do
    buyer = funded_buyer_fixture("0.012345", 1_000)

    %{
      conn: put_req_header(conn, "content-type", "application/json"),
      buyer: buyer,
      member: member_fixture("AB123456"),
      awards_path: ~p"/api/v1/buyers/#{buyer.id}/awards"
    }
  end

  describe "POST awards" do
    test "awards points", %{conn: conn} = context do
      body = %{membership_number: "ab123456", points: 100}

      assert %{"data" => data} =
               conn |> send_json(context.awards_path, body) |> json_response(201)

      assert %{
               "membership_number" => "AB123456",
               "points" => 100,
               "currency" => "EUR",
               "cost_cents" => 123,
               "eur_per_point" => "0.012345"
             } = data

      assert data["buyer_id"] == context.buyer.id
      assert {:ok, _time, 0} = DateTime.from_iso8601(data["awarded_at"])
    end

    test "returns the same response to a repeated request", %{conn: conn} = context do
      body = %{membership_number: "AB123456", points: 100}
      first = conn |> send_json(context.awards_path, body, "key-1") |> json_response(201)
      reversals_path = "#{context.awards_path}/#{first["data"]["id"]}/reversals"
      conn |> send_json(reversals_path, %{points: 10}) |> json_response(201)

      assert conn |> send_json(context.awards_path, body, "key-1") |> json_response(201) == first

      assert %{"error" => %{"code" => "idempotency_conflict"}} =
               conn
               |> send_json(context.awards_path, %{body | points: 101}, "key-1")
               |> json_response(409)
    end

    test "requires one valid idempotency key", %{conn: conn} = context do
      body = Jason.encode!(%{membership_number: "AB123456", points: 100})

      twice = %{
        conn
        | req_headers: [{"idempotency-key", "a"}, {"idempotency-key", "b"} | conn.req_headers]
      }

      for {conn, code} <- [
            {conn, "idempotency_key_required"},
            {put_req_header(conn, "idempotency-key", "two words"), "invalid_idempotency_key"},
            {twice, "invalid_idempotency_key"}
          ] do
        assert %{"error" => %{"code" => ^code}} =
                 conn |> post(context.awards_path, body) |> json_response(400)
      end
    end

    test "says how much is missing when the balance is too low", %{conn: conn} = context do
      body = %{membership_number: "AB123456", points: 100_000}

      assert %{
               "error" => %{
                 "code" => "insufficient_balance",
                 "details" => %{"required_cents" => 123_450, "available_cents" => 1_000}
               }
             } = conn |> send_json(context.awards_path, body) |> json_response(422)
    end

    test "explains invalid requests", %{conn: conn} = context do
      unpriced = buyer_fixture("Unpriced")
      valid = %{membership_number: "AB123456", points: 1}

      for {path, body, status, code} <- [
            {context.awards_path, %{}, 422, "invalid_membership_number"},
            {context.awards_path, %{valid | points: 0}, 422, "invalid_points"},
            {context.awards_path, %{valid | points: "1"}, 422, "invalid_points"},
            {context.awards_path, %{valid | membership_number: "ZZ999999"}, 404,
             "member_not_found"},
            {~p"/api/v1/buyers/#{unique_key()}/awards", valid, 404, "buyer_not_found"},
            {~p"/api/v1/buyers/#{unpriced.id}/awards", valid, 422, "no_price_in_force"}
          ] do
        assert %{"error" => %{"code" => ^code, "message" => _}} =
                 conn |> send_json(path, body) |> json_response(status)
      end
    end
  end

  describe "POST reversals" do
    setup context do
      award = award_fixture(context.buyer, context.member, 100)
      %{award: award, path: "#{context.awards_path}/#{award.id}/reversals"}
    end

    test "reverses points and ignores any member or price sent along", %{conn: conn} = context do
      body = %{points: 50, membership_number: "ZZ999999", eur_per_point: "9"}

      assert %{"data" => data} = conn |> send_json(context.path, body) |> json_response(201)
      # Half of 123 cents is 61.5, which is a tie.
      assert %{"points" => 50, "refund_cents" => 62, "currency" => "EUR"} = data
      assert data["award_id"] == context.award.id
    end

    test "says how many points remain when too many are requested", %{conn: conn} = context do
      conn |> send_json(context.path, %{points: 70}) |> json_response(201)

      assert %{
               "error" => %{
                 "code" => "reversal_exceeds_remaining",
                 "details" => %{"remaining_points" => 30}
               }
             } = conn |> send_json(context.path, %{points: 31}) |> json_response(422)
    end

    test "explains invalid requests", %{conn: conn} = context do
      other_buyer = buyer_fixture("Other")

      for {path, body, status, code} <- [
            {context.path, %{}, 422, "invalid_points"},
            {context.path, %{points: -1}, 422, "invalid_points"},
            {"#{context.awards_path}/#{unique_key()}/reversals", %{points: 1}, 404,
             "award_not_found"},
            {"#{context.awards_path}/x/reversals", %{points: 1}, 404, "award_not_found"},
            {~p"/api/v1/buyers/#{other_buyer.id}/awards/#{context.award.id}/reversals",
             %{points: 1}, 404, "award_not_found"}
          ] do
        assert %{"error" => %{"code" => ^code}} =
                 conn |> send_json(path, body) |> json_response(status)
      end
    end
  end

  describe "GET awards" do
    test "lists awards with their reversals and remaining points", %{conn: conn} = context do
      award = award_fixture(context.buyer, context.member, 100)
      {:ok, reversal} = reverse(award, 40)

      assert %{"data" => [listed], "next_cursor" => nil} =
               conn |> get(context.awards_path) |> json_response(200)

      assert %{"points" => 100, "cost_cents" => 123, "remaining_points" => 60} = listed
      assert [%{"points" => 40}] = listed["reversals"]
      assert hd(listed["reversals"])["id"] == reversal.id
    end

    test "pages", %{conn: conn} = context do
      for points <- 1..3, do: award_fixture(context.buyer, context.member, points)

      assert %{"data" => [%{"points" => 3}, %{"points" => 2}], "next_cursor" => cursor} =
               conn |> get(context.awards_path, limit: "2") |> json_response(200)

      assert %{"data" => [%{"points" => 1}], "next_cursor" => nil} =
               conn |> get(context.awards_path, limit: "2", cursor: cursor) |> json_response(200)
    end

    test "rejects invalid pages and unknown buyers", %{conn: conn} = context do
      for query <- [%{limit: "0"}, %{limit: "many"}, %{limit: ["1"]}, %{cursor: "x"}] do
        assert %{"error" => %{"code" => "invalid_page"}} =
                 conn |> get(context.awards_path, query) |> json_response(422)
      end

      assert %{"error" => %{"code" => "buyer_not_found"}} =
               conn |> get(~p"/api/v1/buyers/#{unique_key()}/awards") |> json_response(404)
    end
  end

  defp send_json(conn, path, body, key \\ unique_key()) do
    conn
    |> put_req_header("idempotency-key", key)
    |> post(path, Jason.encode!(body))
  end
end
