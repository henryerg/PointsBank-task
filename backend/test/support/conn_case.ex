defmodule PointsBankWeb.ConnCase do
  @moduledoc """
  Test case for HTTP API tests. Each test runs in a rolled-back transaction.
  """

  use ExUnit.CaseTemplate
  use Boundary, top_level?: true, check: [in: false, out: false]

  using do
    quote do
      @endpoint PointsBankWeb.Endpoint

      use PointsBankWeb, :verified_routes

      import Plug.Conn
      import Phoenix.ConnTest
      import PointsBank.Fixtures
    end
  end

  setup tags do
    PointsBank.DataCase.setup_sandbox(tags)
    {:ok, conn: Phoenix.ConnTest.build_conn()}
  end
end
