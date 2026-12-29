defmodule PointsBank.Ledger.SafeInteger do
  @moduledoc """
  The range of every amount and balance: 0 to 2^53 - 1.

  JavaScript represents integers in this range exactly, so amounts can be sent as
  JSON numbers. The range is well within a PostgreSQL `bigint`.
  """

  @max 9_007_199_254_740_991

  @spec max() :: pos_integer()
  def max, do: @max

  defguard in_range?(value) when is_integer(value) and value in 0..@max
end
