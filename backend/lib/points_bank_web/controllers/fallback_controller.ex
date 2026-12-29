defmodule PointsBankWeb.FallbackController do
  @moduledoc """
  Translates domain errors into HTTP responses.
  """

  use PointsBankWeb, :controller

  @responses %{
    award_not_found: {:not_found, "This buyer has no award with this ID."},
    balance_limit_exceeded:
      {:unprocessable_entity, "The resulting balance would exceed the supported maximum."},
    buyer_not_found: {:not_found, "No buyer has this ID."},
    cost_out_of_range:
      {:unprocessable_entity, "The cost of the award would exceed the supported maximum."},
    idempotency_conflict:
      {:conflict, "This Idempotency-Key was already used for a different request."},
    idempotency_key_required: {:bad_request, "The Idempotency-Key header is required."},
    insufficient_balance:
      {:unprocessable_entity, "The prepaid balance does not cover the cost of the award."},
    invalid_amount:
      {:unprocessable_entity,
       "amount_cents must be a positive integer number of cents, at most 9007199254740991."},
    invalid_idempotency_key:
      {:bad_request,
       "The Idempotency-Key header must be sent once, with 1 to 255 visible ASCII characters."},
    invalid_membership_number:
      {:unprocessable_entity, "membership_number must be 6 to 20 letters and digits."},
    invalid_page:
      {:unprocessable_entity,
       "limit must be between 1 and 100, and cursor the next_cursor of a previous page."},
    invalid_period:
      {:unprocessable_entity,
       "from and to must be dates (YYYY-MM-DD), with to 1 to 366 days after from. to is excluded."},
    invalid_points:
      {:unprocessable_entity,
       "points must be a positive integer number of points, at most 9007199254740991."},
    member_not_found: {:not_found, "No member has this membership number."},
    no_price_in_force:
      {:unprocessable_entity, "No price is in force for this buyer, so it cannot award points."},
    period_not_closed:
      {:unprocessable_entity,
       "The period has not ended yet (UTC), so its statement cannot be finalized."},
    reversal_exceeds_remaining:
      {:unprocessable_entity, "The award has fewer points left to reverse."},
    statement_inconsistent:
      {:internal_server_error,
       "The entries do not agree with the ledger, so there is no statement. This was logged."}
  }

  def call(conn, {:error, {code, details}}), do: respond(conn, code, %{details: details})
  def call(conn, {:error, code}), do: respond(conn, code, %{})

  defp respond(conn, code, assigns) do
    {status, message} = Map.fetch!(@responses, code)

    conn
    |> put_status(status)
    |> put_view(json: PointsBankWeb.ErrorJSON)
    |> render(:error, Map.merge(assigns, %{code: code, message: message}))
  end
end
