defmodule PointsBank.Ledger.Journal do
  @moduledoc """
  One financial event: a set of postings whose debits equal their credits in EUR
  and, separately, in points.

  A reversal names the journal it reverses. No other kind does.
  """

  alias PointsBank.Ledger.{Account, Posting}

  @kinds [:top_up, :award, :reversal]

  @enforce_keys [:kind, :postings]
  defstruct [:kind, :postings, :reverses_journal_id]

  @type kind :: :top_up | :award | :reversal
  @type t :: %__MODULE__{
          kind: kind(),
          postings: [Posting.t(), ...],
          reverses_journal_id: Ecto.UUID.t() | nil
        }
  @type error ::
          :invalid_kind | :invalid_reference | :no_postings | {:unbalanced, Account.unit()}

  @spec kinds() :: [kind()]
  def kinds, do: @kinds

  @spec new(kind(), [Posting.t()], Ecto.UUID.t() | nil) :: {:ok, t()} | {:error, error()}
  def new(kind, postings, reverses_journal_id \\ nil)

  def new(kind, _postings, _reverses) when kind not in @kinds, do: {:error, :invalid_kind}
  def new(_kind, [], _reverses), do: {:error, :no_postings}

  def new(kind, _postings, reverses) when kind == :reversal == is_nil(reverses),
    do: {:error, :invalid_reference}

  def new(kind, postings, reverses) do
    case unbalanced_unit(postings) do
      nil -> {:ok, %__MODULE__{kind: kind, postings: postings, reverses_journal_id: reverses}}
      unit -> {:error, {:unbalanced, unit}}
    end
  end

  @doc "The net balance change of each buyer and member account in the journal, by account ID."
  @spec owned_balance_changes(t()) :: %{Ecto.UUID.t() => integer()}
  def owned_balance_changes(%__MODULE__{postings: postings}) do
    postings
    |> Enum.filter(&Account.owned?(&1.account))
    |> sum_by(& &1.account.id, &Posting.balance_change/1)
  end

  defp unbalanced_unit(postings) do
    postings
    |> sum_by(&Posting.unit/1, &debit_minus_credit/1)
    |> Enum.find_value(fn {unit, difference} -> if difference != 0, do: unit end)
  end

  defp debit_minus_credit(%Posting{direction: :debit} = posting), do: Posting.quantity(posting)
  defp debit_minus_credit(%Posting{direction: :credit} = posting), do: -Posting.quantity(posting)

  defp sum_by(postings, key_fun, value_fun) do
    postings
    |> Enum.group_by(key_fun, value_fun)
    |> Map.new(fn {key, values} -> {key, Enum.sum(values)} end)
  end
end
