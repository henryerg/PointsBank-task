defmodule PointsBank.Ledger.TopUp do
  @moduledoc """
  The journal for funds already received from a buyer: the programme holds more cash
  and owes the buyer the same amount.
  """

  alias PointsBank.Ledger.{Account, Journal, MonetaryAmount, Posting}

  @spec journal(Account.t(), Account.t(), term()) ::
          {:ok, Journal.t()} | {:error, :invalid_amount}
  def journal(
        %Account{type: :programme_cash} = programme_cash,
        %Account{type: :buyer_prepaid} = buyer_prepaid,
        amount_cents
      ) do
    with {:ok, amount} <- positive_amount(amount_cents),
         {:ok, postings} <- Posting.transfer(programme_cash, buyer_prepaid, amount) do
      Journal.new(:top_up, postings)
    end
  end

  defp positive_amount(0), do: {:error, :invalid_amount}
  defp positive_amount(amount_cents), do: MonetaryAmount.new(amount_cents)
end
