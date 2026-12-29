defmodule PointsBank.Reporting.StatementEntry do
  @moduledoc """
  One top-up, award or reversal on a buyer's statement.

  `amount_cents` is never negative; the type says in which direction it moved. Awards and
  reversals also have points, a member and the price of the award, which describe the
  entry. The amount is not calculated from them.
  """

  @enforce_keys [:id, :type, :occurred_at, :amount_cents]
  defstruct [
    :id,
    :type,
    :occurred_at,
    :amount_cents,
    :award_id,
    :membership_number,
    :points,
    :eur_per_point
  ]

  @type type :: :top_up | :award | :reversal
  @type t :: %__MODULE__{
          id: Ecto.UUID.t(),
          type: type(),
          occurred_at: DateTime.t(),
          amount_cents: non_neg_integer(),
          award_id: Ecto.UUID.t() | nil,
          membership_number: String.t() | nil,
          points: pos_integer() | nil,
          eur_per_point: Decimal.t() | nil
        }

  @types [:top_up, :award, :reversal]

  @spec types() :: [type()]
  def types, do: @types

  @doc "Sorts entries by time. The ID decides between entries of the same moment."
  @spec sort([t()]) :: [t()]
  def sort(entries) do
    Enum.sort_by(entries, &{DateTime.to_unix(&1.occurred_at, :microsecond), &1.id})
  end
end
