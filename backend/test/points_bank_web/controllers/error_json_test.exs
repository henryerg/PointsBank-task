defmodule PointsBankWeb.ErrorJSONTest do
  use ExUnit.Case, async: true

  alias PointsBankWeb.ErrorJSON

  test "renders unhandled errors in the format of every other error" do
    assert ErrorJSON.render("404.json", %{}) ==
             %{error: %{code: "not_found", message: "Not Found"}}

    assert ErrorJSON.render("500.json", %{}) ==
             %{error: %{code: "internal_server_error", message: "Internal Server Error"}}
  end
end
