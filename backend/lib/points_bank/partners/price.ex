defmodule PointsBank.Partners.Price do
  @moduledoc """
  What one point costs a buyer, in EUR, from a given moment until the next price.

  A price is never changed. A new one is scheduled instead.
  """

  alias PointsBank.Ledger.{MonetaryAmount, PointsQuantity}

  @max_decimal_places 8
  @upper_limit Decimal.new(10_000)
  @cents_per_eur 100

  @enforce_keys [:id, :buyer_id, :eur_per_point, :effective_from]
  defstruct [:id, :buyer_id, :eur_per_point, :effective_from]

  @type t :: %__MODULE__{
          id: Ecto.UUID.t(),
          buyer_id: Ecto.UUID.t(),
          eur_per_point: Decimal.t(),
          effective_from: DateTime.t()
        }

  @doc """
  Checks that a new price is exact and does not apply to the past.

  Prices are rejected, not rounded, if they have more than #{@max_decimal_places}
  decimal places.
  """
  @spec validate_new(t(), DateTime.t()) :: :ok | {:error, :invalid_price | :effective_in_past}
  def validate_new(%__MODULE__{} = price, now) do
    cond do
      not valid_rate?(price.eur_per_point) -> {:error, :invalid_price}
      DateTime.before?(price.effective_from, now) -> {:error, :effective_in_past}
      true -> :ok
    end
  end

  @doc """
  The cost of a number of points, rounded once to whole cents, half to even.

  The product is exact: it needs at most 31 digits and `Decimal` keeps 34. The cost is
  zero when it is half a cent or less.
  """
  @spec cost(t(), PointsQuantity.t()) :: {:ok, MonetaryAmount.t()} | {:error, :cost_out_of_range}
  def cost(%__MODULE__{eur_per_point: eur_per_point}, %PointsQuantity{points: points}) do
    cents =
      eur_per_point
      |> Decimal.mult(points)
      |> Decimal.mult(@cents_per_eur)
      |> Decimal.round(0, :half_even)
      |> Decimal.to_integer()

    with {:error, :invalid_amount} <- MonetaryAmount.new(cents), do: {:error, :cost_out_of_range}
  end

  defp valid_rate?(%Decimal{coef: coefficient} = rate) when is_integer(coefficient) do
    Decimal.positive?(rate) and Decimal.lt?(rate, @upper_limit) and
      rate |> Decimal.normalize() |> Decimal.scale() <= @max_decimal_places
  end

  defp valid_rate?(_rate), do: false
end
