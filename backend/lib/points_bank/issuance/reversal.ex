defmodule PointsBank.Issuance.Reversal do
  @moduledoc """
  The undoing of some or all points of one award.
  """

  @enforce_keys [:id, :award_id, :points, :refund_cents, :reversed_at]
  defstruct [:id, :award_id, :points, :refund_cents, :reversed_at]

  @type t :: %__MODULE__{
          id: Ecto.UUID.t(),
          award_id: Ecto.UUID.t(),
          points: pos_integer(),
          refund_cents: non_neg_integer(),
          reversed_at: DateTime.t()
        }
end
