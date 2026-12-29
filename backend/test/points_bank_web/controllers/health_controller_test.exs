defmodule PointsBankWeb.HealthControllerTest do
  use PointsBankWeb.ConnCase, async: true

  test "reports ok when the database answers", %{conn: conn} do
    conn = get(conn, ~p"/api/health")

    assert json_response(conn, 200) == %{"status" => "ok"}
  end
end
