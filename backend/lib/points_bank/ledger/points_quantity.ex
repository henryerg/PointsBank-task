defmodule PointsBank.Ledger.PointsQuantity do
  @moduledoc """
  A positive, whole number of points.
  """

  import PointsBank.Ledger.SafeInteger, only: [in_range?: 1]

  @enforce_keys [:points]
  defstruct [:points]

  @type t :: %__MODULE__{points: pos_integer()}

  @spec new(term()) :: {:ok, t()} | {:error, :invalid_points}
  def new(points) when in_range?(points) and points > 0, do: {:ok, %__MODULE__{points: points}}
  def new(_points), do: {:error, :invalid_points}
end
