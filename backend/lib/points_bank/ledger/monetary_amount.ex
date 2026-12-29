defmodule PointsBank.Ledger.MonetaryAmount do
  @moduledoc """
  A non-negative amount of EUR in whole cents.

  Zero is valid, because a small award can cost less than half a cent.
  """

  import PointsBank.Ledger.SafeInteger, only: [in_range?: 1]

  @enforce_keys [:cents]
  defstruct [:cents]

  @type t :: %__MODULE__{cents: non_neg_integer()}

  @spec new(term()) :: {:ok, t()} | {:error, :invalid_amount}
  def new(cents) when in_range?(cents), do: {:ok, %__MODULE__{cents: cents}}
  def new(_cents), do: {:error, :invalid_amount}
end
