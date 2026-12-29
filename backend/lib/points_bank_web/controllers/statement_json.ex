defmodule PointsBankWeb.StatementJSON do
  alias PointsBankWeb.PriceFormat

  def show(%{statement: statement}) do
    %{
      data: %{
        id: statement.id,
        buyer_id: statement.buyer_id,
        status: statement.status,
        period: %{from: statement.period.from, to: statement.period.to},
        as_of: statement.as_of,
        currency: "EUR",
        totals: Map.from_struct(statement.totals),
        entries: Enum.map(statement.entries, &entry/1)
      }
    }
  end

  defp entry(entry) do
    %{
      id: entry.id,
      type: entry.type,
      occurred_at: entry.occurred_at,
      amount_cents: entry.amount_cents,
      award_id: entry.award_id,
      membership_number: entry.membership_number,
      points: entry.points,
      eur_per_point: entry.eur_per_point && PriceFormat.to_string(entry.eur_per_point)
    }
  end
end
