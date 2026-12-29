defmodule PointsBankWeb.ReversalJSON do
  def show(%{reversal: reversal}), do: %{data: data(reversal)}

  def data(reversal) do
    %{
      id: reversal.id,
      award_id: reversal.award_id,
      points: reversal.points,
      currency: "EUR",
      refund_cents: reversal.refund_cents,
      reversed_at: reversal.reversed_at
    }
  end
end
