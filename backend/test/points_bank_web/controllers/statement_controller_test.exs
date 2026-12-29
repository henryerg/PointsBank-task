defmodule PointsBankWeb.StatementControllerTest do
  use PointsBankWeb.ConnCase, async: true

  setup %{conn: conn} do
    buyer = funded_buyer_fixture("0.012345", 1_000, ~U[2025-12-31 12:00:00.000000Z])

    award =
      buyer
      |> award_fixture(member_fixture("AB123456"), 100)
      |> backdate(~U[2026-01-10 09:00:00.000000Z])

    %{
      conn: put_req_header(conn, "content-type", "application/json"),
      award: award,
      buyer: buyer,
      path: ~p"/api/v1/buyers/#{buyer.id}/statements",
      period: %{"from" => "2026-01-01", "to" => "2026-02-01"}
    }
  end

  test "GET shows the statement of a period without storing it", %{conn: conn} = context do
    assert %{"data" => data} = conn |> get(context.path, context.period) |> json_response(200)

    assert %{
             "id" => nil,
             "status" => "closed",
             "currency" => "EUR",
             "period" => %{"from" => "2026-01-01", "to" => "2026-02-01"},
             "totals" => %{
               "opening_balance_cents" => 1_000,
               "top_ups_cents" => 0,
               "awards_cents" => 123,
               "reversals_cents" => 0,
               "closing_balance_cents" => 877
             }
           } = data

    assert data["buyer_id"] == context.buyer.id

    assert data["entries"] == [
             %{
               "id" => context.award.id,
               "type" => "award",
               "occurred_at" => "2026-01-10T09:00:00.000000Z",
               "amount_cents" => 123,
               "award_id" => context.award.id,
               "membership_number" => "AB123456",
               "points" => 100,
               "eur_per_point" => "0.012345"
             }
           ]

    assert PointsBank.Repo.aggregate("statements", :count) == 0
  end

  test "POST finalizes once, and GET then returns the same document", %{conn: conn} = context do
    body = Jason.encode!(context.period)
    created = conn |> post(context.path, body) |> json_response(201)

    assert %{"data" => %{"id" => <<_::288>>, "status" => "finalized"}} = created
    assert conn |> post(context.path, body) |> json_response(200) == created
    assert conn |> get(context.path, context.period) |> json_response(200) == created
    assert PointsBank.Repo.aggregate("oban_jobs", :count) == 1
  end

  test "explains invalid requests", %{conn: conn} = context do
    today = Date.utc_today()
    open = Jason.encode!(%{from: today, to: Date.add(today, 1)})
    unknown = ~p"/api/v1/buyers/#{Ecto.UUID.generate()}/statements"

    for {conn, status, code} <- [
          {get(conn, context.path), 422, "invalid_period"},
          {get(conn, context.path, %{from: "2026-02-01", to: "2026-01-01"}), 422,
           "invalid_period"},
          # PostgreSQL has no timestamps this old.
          {get(conn, context.path, %{from: "-9999-01-01", to: "-9999-02-01"}), 422,
           "invalid_period"},
          {get(conn, unknown, context.period), 404, "buyer_not_found"},
          {post(conn, context.path, "{}"), 422, "invalid_period"},
          {post(conn, context.path, open), 422, "period_not_closed"},
          {post(conn, unknown, open), 404, "buyer_not_found"}
        ] do
      assert %{"error" => %{"code" => ^code, "message" => _}} = json_response(conn, status)
    end
  end
end
