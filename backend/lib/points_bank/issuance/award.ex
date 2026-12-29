defmodule PointsBank.Issuance.Award do
  @moduledoc """
  Points given to a member and paid by a buyer, at the price in force at that moment.

  An award never changes. Its reversals are separate events, listed oldest first.
  """

  alias PointsBank.Issuance.{RefundAllocation, Reversal}
  alias PointsBank.Ledger.{MonetaryAmount, PointsQuantity}

  @enforce_keys [
    :id,
    :buyer_id,
    :member_id,
    :membership_number,
    :journal_id,
    :points,
    :cost_cents,
    :price_id,
    :eur_per_point,
    :awarded_at,
    :reversals
  ]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          id: Ecto.UUID.t(),
          buyer_id: Ecto.UUID.t(),
          member_id: Ecto.UUID.t(),
          membership_number: String.t(),
          journal_id: Ecto.UUID.t(),
          points: pos_integer(),
          cost_cents: non_neg_integer(),
          price_id: Ecto.UUID.t(),
          eur_per_point: Decimal.t(),
          awarded_at: DateTime.t(),
          reversals: [Reversal.t()]
        }

  @type insufficient_balance ::
          {:insufficient_balance,
           %{required_cents: pos_integer(), available_cents: non_neg_integer()}}

  @type exceeds_remaining ::
          {:reversal_exceeds_remaining, %{remaining_points: non_neg_integer()}}

  @doc "Checks that a buyer's prepaid balance covers the cost of an award."
  @spec check_funds(MonetaryAmount.t(), non_neg_integer()) ::
          :ok | {:error, insufficient_balance()}
  def check_funds(%MonetaryAmount{cents: cost_cents}, available_cents) do
    if cost_cents <= available_cents do
      :ok
    else
      details = %{required_cents: cost_cents, available_cents: available_cents}
      {:error, {:insufficient_balance, details}}
    end
  end

  @doc """
  The refund for reversing more points of the award.

  It depends only on the original cost and the points reversed so far, never on the
  buyer's current price.
  """
  @spec refund(t(), PointsQuantity.t()) ::
          {:ok, MonetaryAmount.t()} | {:error, exceeds_remaining()}
  def refund(%__MODULE__{} = award, %PointsQuantity{points: points}) do
    remaining_points = remaining_points(award)

    if points <= remaining_points do
      cumulative_points = reversed_points(award) + points

      cumulative_cents =
        RefundAllocation.cumulative_cents(award.cost_cents, award.points, cumulative_points)

      MonetaryAmount.new(cumulative_cents - refunded_cents(award))
    else
      {:error, {:reversal_exceeds_remaining, %{remaining_points: remaining_points}}}
    end
  end

  @spec reversed_points(t()) :: non_neg_integer()
  def reversed_points(%__MODULE__{reversals: reversals}), do: Enum.sum_by(reversals, & &1.points)

  @spec remaining_points(t()) :: non_neg_integer()
  def remaining_points(%__MODULE__{} = award), do: award.points - reversed_points(award)

  @spec refunded_cents(t()) :: non_neg_integer()
  def refunded_cents(%__MODULE__{reversals: reversals}),
    do: Enum.sum_by(reversals, & &1.refund_cents)
end
