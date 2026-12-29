defmodule PointsBank.Reporting.Statement do
  @moduledoc """
  What happened to a buyer's prepaid balance during a period.

  | Status | Meaning |
  |---|---|
  | `open` | The period has not ended, so entries can still be added |
  | `closed` | The period has ended and the figures are final |
  | `finalized` | Closed, and stored as an immutable document |

  `as_of` is when the figures were read. Only a finalized statement has an ID.
  """

  alias PointsBank.Reporting.{StatementEntry, StatementPeriod, StatementTotals}

  @enforce_keys [:buyer_id, :period, :status, :as_of, :totals, :entries]
  defstruct [:id | @enforce_keys]

  @type status :: :open | :closed | :finalized
  @type t :: %__MODULE__{
          id: Ecto.UUID.t() | nil,
          buyer_id: Ecto.UUID.t(),
          period: StatementPeriod.t(),
          status: status(),
          as_of: DateTime.t(),
          totals: StatementTotals.t(),
          entries: [StatementEntry.t()]
        }

  @type figures :: %{
          opening_balance_cents: non_neg_integer(),
          closing_balance_cents: non_neg_integer(),
          entries: [StatementEntry.t()]
        }

  @doc """
  Builds the statement of a period as it was at the moment `as_of`.

  Both balances come from the ledger. If the entries do not explain the difference
  between them, there is no statement to show.
  """
  @spec new(Ecto.UUID.t(), StatementPeriod.t(), DateTime.t(), figures()) ::
          {:ok, t()} | {:error, :statement_inconsistent}
  def new(buyer_id, period, as_of, figures) do
    totals = StatementTotals.new(figures.opening_balance_cents, figures.entries)

    if totals.closing_balance_cents == figures.closing_balance_cents do
      {:ok,
       %__MODULE__{
         buyer_id: buyer_id,
         period: period,
         status: if(StatementPeriod.closed?(period, as_of), do: :closed, else: :open),
         as_of: as_of,
         totals: totals,
         entries: StatementEntry.sort(figures.entries)
       }}
    else
      {:error, :statement_inconsistent}
    end
  end

  @doc "Turns the statement of a closed period into a document with an ID."
  @spec finalize(t(), Ecto.UUID.t()) :: {:ok, t()} | {:error, :period_not_closed}
  def finalize(%__MODULE__{status: :closed} = statement, id),
    do: {:ok, %{statement | id: id, status: :finalized}}

  def finalize(%__MODULE__{status: :open}, _id), do: {:error, :period_not_closed}
end
