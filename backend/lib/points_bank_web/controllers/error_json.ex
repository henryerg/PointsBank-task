defmodule PointsBankWeb.ErrorJSON do
  @moduledoc """
  Renders errors that no controller handled, such as unknown routes and crashes.
  """

  # "404.json" becomes "Not Found".
  def render(template, _assigns) do
    %{errors: %{detail: Phoenix.Controller.status_message_from_template(template)}}
  end
end
