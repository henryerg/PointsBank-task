defmodule PointsBankWeb.ErrorJSON do
  @moduledoc """
  The body of every error response: a stable `code` for programs, a `message` for
  people, and `details` for errors that have figures to report.
  """

  def render("error.json", %{code: code, message: message, details: details}),
    do: %{error: %{code: code, message: message, details: details}}

  def render("error.json", %{code: code, message: message}), do: body(code, message)

  # Errors that no controller handled, such as "404.json" for an unknown route.
  def render(template, _assigns) do
    message = Phoenix.Controller.status_message_from_template(template)
    code = message |> String.downcase() |> String.replace(" ", "_")

    body(code, message)
  end

  defp body(code, message), do: %{error: %{code: code, message: message}}
end
