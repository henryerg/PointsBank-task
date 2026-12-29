defmodule PointsBank.Ledger.Account do
  @moduledoc """
  A ledger account. Its type determines its unit, its normal side and whether it
  belongs to a buyer or member.

  | Type                | Unit      | Normal side | Owner  |
  |---------------------|-----------|-------------|--------|
  | `programme_cash`    | EUR cents | debit       | none   |
  | `buyer_prepaid`     | EUR cents | credit      | buyer  |
  | `member_obligation` | EUR cents | credit      | none   |
  | `points_issued`     | points    | debit       | none   |
  | `member_points`     | points    | credit      | member |

  Postings on the normal side increase the balance; postings on the other side
  decrease it.
  """

  alias PointsBank.Ledger.SafeInteger

  @properties %{
    programme_cash: %{unit: :eur_cents, normal_side: :debit, owned?: false},
    buyer_prepaid: %{unit: :eur_cents, normal_side: :credit, owned?: true},
    member_obligation: %{unit: :eur_cents, normal_side: :credit, owned?: false},
    points_issued: %{unit: :points, normal_side: :debit, owned?: false},
    member_points: %{unit: :points, normal_side: :credit, owned?: true}
  }
  @types Map.keys(@properties)

  @enforce_keys [:id, :type]
  defstruct [:id, :type, :owner_id]

  @type type ::
          :programme_cash | :buyer_prepaid | :member_obligation | :points_issued | :member_points
  @type unit :: :eur_cents | :points
  @type side :: :debit | :credit
  @type t :: %__MODULE__{id: Ecto.UUID.t(), type: type(), owner_id: Ecto.UUID.t() | nil}

  @spec types() :: [type()]
  def types, do: @types

  @spec unit(t()) :: unit()
  def unit(%__MODULE__{type: type}), do: @properties[type].unit

  @spec normal_side(t()) :: side()
  def normal_side(%__MODULE__{type: type}), do: @properties[type].normal_side

  @doc "Whether the account belongs to a buyer or member, and so has a stored balance."
  @spec owned?(t()) :: boolean()
  def owned?(%__MODULE__{type: type}), do: @properties[type].owned?

  @doc "Applies a change to a balance that must stay between zero and the safe maximum."
  @spec change_balance(non_neg_integer(), integer()) ::
          {:ok, non_neg_integer()} | {:error, :insufficient_balance | :balance_limit_exceeded}
  def change_balance(balance, change) do
    new_balance = balance + change

    cond do
      new_balance < 0 -> {:error, :insufficient_balance}
      new_balance > SafeInteger.max() -> {:error, :balance_limit_exceeded}
      true -> {:ok, new_balance}
    end
  end
end
