defmodule PointsBank.Issuance.Exchange do
  @moduledoc """
  The journals of awards and reversals.

  An award exchanges the buyer's prepaid value for a member's points: what the programme
  owed the buyer, it now owes the member. A reversal is its mirror image.
  """

  alias PointsBank.Ledger.{Account, Journal, MonetaryAmount, PointsQuantity, Posting}

  @enforce_keys [:buyer_prepaid, :member_obligation, :points_issued, :member_points]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          buyer_prepaid: Account.t(),
          member_obligation: Account.t(),
          points_issued: Account.t(),
          member_points: Account.t()
        }

  @spec award_journal(t(), MonetaryAmount.t(), PointsQuantity.t()) ::
          {:ok, Journal.t()} | {:error, Posting.error() | Journal.error()}
  def award_journal(%__MODULE__{} = accounts, cost, points) do
    with {:ok, eur} <- Posting.transfer(accounts.buyer_prepaid, accounts.member_obligation, cost),
         {:ok, issued} <- Posting.transfer(accounts.points_issued, accounts.member_points, points) do
      Journal.new(:award, eur ++ issued)
    end
  end

  @spec reversal_journal(t(), MonetaryAmount.t(), PointsQuantity.t(), Ecto.UUID.t()) ::
          {:ok, Journal.t()} | {:error, Posting.error() | Journal.error()}
  def reversal_journal(%__MODULE__{} = accounts, refund, points, award_journal_id) do
    with {:ok, eur} <-
           Posting.transfer(accounts.member_obligation, accounts.buyer_prepaid, refund),
         {:ok, withdrawn} <-
           Posting.transfer(accounts.member_points, accounts.points_issued, points) do
      Journal.new(:reversal, eur ++ withdrawn, award_journal_id)
    end
  end
end
