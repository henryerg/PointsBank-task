defmodule PointsBankWeb.FallbackController do
  @moduledoc """
  Translates domain errors into HTTP responses.
  """

  use PointsBankWeb, :controller

  @responses %{
    buyer_not_found: {:not_found, "No buyer has this ID."},
    member_not_found: {:not_found, "No member has this membership number."},
    invalid_amount:
      {:unprocessable_entity,
       "amount_cents must be a positive integer number of cents, at most 9007199254740991."},
    balance_limit_exceeded:
      {:unprocessable_entity, "The resulting balance would exceed the supported maximum."}
  }

  def call(conn, {:error, code}) do
    {status, message} = Map.fetch!(@responses, code)

    conn
    |> put_status(status)
    |> put_view(json: PointsBankWeb.ErrorJSON)
    |> render(:error, code: code, message: message)
  end
end
