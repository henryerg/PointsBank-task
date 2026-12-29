defmodule PointsBank.Reporting.StatementTotals do
  @moduledoc """
  The figures of a statement, in cents:

      closing balance = opening balance + top-ups - awards + reversals
  """

  alias PointsBank.Reporting.StatementEntry

  @enforce_keys [
    :opening_balance_cents,
    :top_ups_cents,
    :awards_cents,
    :reversals_cents,
    :closing_balance_cents
  ]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          opening_balance_cents: non_neg_integer(),
          top_ups_cents: non_neg_integer(),
          awards_cents: non_neg_integer(),
          reversals_cents: non_neg_integer(),
          closing_balance_cents: integer()
        }

  @spec new(non_neg_integer(), [StatementEntry.t()]) :: t()
  def new(opening_balance_cents, entries) do
    top_ups_cents = sum(entries, :top_up)
    awards_cents = sum(entries, :award)
    reversals_cents = sum(entries, :reversal)

    %__MODULE__{
      opening_balance_cents: opening_balance_cents,
      top_ups_cents: top_ups_cents,
      awards_cents: awards_cents,
      reversals_cents: reversals_cents,
      closing_balance_cents:
        opening_balance_cents + top_ups_cents - awards_cents + reversals_cents
    }
  end

  defp sum(entries, type) do
    entries |> Enum.filter(&(&1.type == type)) |> Enum.sum_by(& &1.amount_cents)
  end
end
