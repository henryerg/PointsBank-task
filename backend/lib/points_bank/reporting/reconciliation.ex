defmodule PointsBank.Reporting.Reconciliation do
  @moduledoc """
  The recorded result of checking the ledger once.
  """

  alias PointsBank.Ledger

  @enforce_keys [:id, :checked_at, :journal_count, :account_count, :discrepancies]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          id: Ecto.UUID.t(),
          checked_at: DateTime.t(),
          journal_count: non_neg_integer(),
          account_count: non_neg_integer(),
          discrepancies: [Ledger.integrity_discrepancy()]
        }
end
