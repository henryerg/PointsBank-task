defmodule PointsBank.Ledger.Posting do
  @moduledoc """
  One debit or credit of a positive amount to an account of the same unit.
  """

  alias PointsBank.Ledger.{Account, MonetaryAmount, PointsQuantity}

  @enforce_keys [:account, :direction, :amount]
  defstruct [:account, :direction, :amount]

  @type amount :: MonetaryAmount.t() | PointsQuantity.t()
  @type t :: %__MODULE__{account: Account.t(), direction: Account.side(), amount: amount()}
  @type error :: :invalid_direction | :invalid_amount | :unit_mismatch

  @spec new(Account.t(), Account.side(), amount()) :: {:ok, t()} | {:error, error()}
  def new(%Account{} = account, direction, amount) do
    cond do
      direction not in [:debit, :credit] -> {:error, :invalid_direction}
      not positive?(amount) -> {:error, :invalid_amount}
      unit_of(amount) != Account.unit(account) -> {:error, :unit_mismatch}
      true -> {:ok, %__MODULE__{account: account, direction: direction, amount: amount}}
    end
  end

  @doc """
  Builds the two postings that debit one account and credit another.

  Zero cents produce no postings: nothing moves, and a posting must be positive.
  """
  @spec transfer(Account.t(), Account.t(), amount()) :: {:ok, [t()]} | {:error, error()}
  def transfer(_debited, _credited, %MonetaryAmount{cents: 0}), do: {:ok, []}

  def transfer(debited, credited, amount) do
    with {:ok, debit} <- new(debited, :debit, amount),
         {:ok, credit} <- new(credited, :credit, amount) do
      {:ok, [debit, credit]}
    end
  end

  @spec unit(t()) :: Account.unit()
  def unit(%__MODULE__{amount: amount}), do: unit_of(amount)

  @doc "The amount as an integer, in the unit of the posting."
  @spec quantity(t()) :: pos_integer()
  def quantity(%__MODULE__{amount: amount}), do: quantity_of(amount)

  @doc "How much the posting increases (positive) or decreases the account's balance."
  @spec balance_change(t()) :: integer()
  def balance_change(%__MODULE__{account: account, direction: direction} = posting) do
    if direction == Account.normal_side(account), do: quantity(posting), else: -quantity(posting)
  end

  defp positive?(%MonetaryAmount{} = amount), do: quantity_of(amount) > 0
  defp positive?(%PointsQuantity{} = amount), do: quantity_of(amount) > 0
  defp positive?(_amount), do: false

  defp unit_of(%MonetaryAmount{}), do: :eur_cents
  defp unit_of(%PointsQuantity{}), do: :points

  defp quantity_of(%MonetaryAmount{cents: cents}), do: cents
  defp quantity_of(%PointsQuantity{points: points}), do: points
end
