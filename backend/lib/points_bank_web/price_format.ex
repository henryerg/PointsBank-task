defmodule PointsBankWeb.PriceFormat do
  @moduledoc """
  Writes a price per point the same way in every response.
  """

  @doc "An exact decimal string without trailing zeros or an exponent."
  @spec to_string(Decimal.t()) :: String.t()
  def to_string(eur_per_point),
    do: eur_per_point |> Decimal.normalize() |> Decimal.to_string(:normal)
end
