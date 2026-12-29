defmodule PointsBank.Issuance.RefundAllocation do
  @moduledoc """
  Divides the cost of an award over the points reversed from it.

  The total refunded so far is always the proportional share of the cost, rounded half
  to even. Each refund is the difference from the previous total, so rounding never
  accumulates, and reversing every point refunds the exact cost.
  """

  @doc "The total to have refunded once `reversed_points` of the award are reversed."
  @spec cumulative_cents(non_neg_integer(), pos_integer(), non_neg_integer()) :: non_neg_integer()
  def cumulative_cents(cost_cents, awarded_points, reversed_points)
      when reversed_points in 0..awarded_points//1 do
    divide_half_even(cost_cents * reversed_points, awarded_points)
  end

  # Integers keep the division exact. A quotient cut off to a number of digits could
  # turn a value next to a tie into a tie.
  defp divide_half_even(dividend, divisor) do
    quotient = div(dividend, divisor)
    twice_remainder = 2 * rem(dividend, divisor)

    cond do
      twice_remainder < divisor -> quotient
      twice_remainder > divisor -> quotient + 1
      true -> quotient + rem(quotient, 2)
    end
  end
end
