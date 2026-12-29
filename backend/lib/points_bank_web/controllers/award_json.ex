defmodule PointsBankWeb.AwardJSON do
  alias PointsBankWeb.ReversalJSON

  def index(%{awards: awards, next_cursor: next_cursor}) do
    %{data: Enum.map(awards, &with_reversals/1), next_cursor: next_cursor}
  end

  # Contains nothing that a later reversal changes, so that a repeated request gets the
  # same response.
  def show(%{award: award}), do: %{data: data(award)}

  defp data(award) do
    %{
      id: award.id,
      buyer_id: award.buyer_id,
      membership_number: award.membership_number,
      points: award.points,
      currency: "EUR",
      cost_cents: award.cost_cents,
      price_id: award.price_id,
      eur_per_point: award.eur_per_point |> Decimal.normalize() |> Decimal.to_string(:normal),
      awarded_at: award.awarded_at
    }
  end

  defp with_reversals(award) do
    Map.merge(data(award), %{
      remaining_points: award.points - Enum.sum_by(award.reversals, & &1.points),
      reversals: Enum.map(award.reversals, &ReversalJSON.data/1)
    })
  end
end
