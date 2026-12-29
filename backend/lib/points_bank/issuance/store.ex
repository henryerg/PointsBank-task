defmodule PointsBank.Issuance.Store do
  @moduledoc """
  Reads and writes awards and reversals. It holds no business rules.

  The tables contain no points or money. Those are read from the ledger, so an award
  cannot disagree with its journal.
  """

  import Ecto.Query

  alias PointsBank.Issuance.{Award, Reversal}
  alias PointsBank.Issuance.Schemas.{AwardRecord, ReversalRecord}
  alias PointsBank.{Ledger, Membership, Repo}

  @type award_reference :: %{
          id: Ecto.UUID.t(),
          member_id: Ecto.UUID.t(),
          journal_id: Ecto.UUID.t()
        }

  @spec insert_award(map()) :: :ok
  def insert_award(attributes) do
    AwardRecord |> struct!(attributes) |> Repo.insert!()
    :ok
  end

  @spec insert_reversal(map()) :: :ok
  def insert_reversal(attributes) do
    ReversalRecord |> struct!(attributes) |> Repo.insert!()
    :ok
  end

  @doc "Locks a buyer's award until the transaction ends, so that its reversals take turns."
  @spec lock_award(Ecto.UUID.t(), Ecto.UUID.t()) ::
          {:ok, award_reference()} | {:error, :award_not_found}
  def lock_award(buyer_id, award_id) do
    query =
      from award in AwardRecord,
        where: award.id == ^award_id and award.buyer_id == ^buyer_id,
        lock: "FOR UPDATE",
        select: map(award, [:id, :member_id, :journal_id])

    case Repo.one(query) do
      nil -> {:error, :award_not_found}
      award -> {:ok, award}
    end
  end

  @doc "Reads an award that is known to exist, with its reversals."
  @spec get_award!(Ecto.UUID.t()) :: Award.t()
  def get_award!(award_id) do
    [award] = AwardRecord |> Repo.get!(award_id) |> List.wrap() |> to_awards()
    award
  end

  @doc "Reads a reversal that is known to exist."
  @spec get_reversal!(Ecto.UUID.t()) :: Reversal.t()
  def get_reversal!(reversal_id) do
    record = Repo.get!(ReversalRecord, reversal_id)
    to_reversal(record, Ledger.movements([record.journal_id]))
  end

  @doc "The time and ID by which a buyer's award is sorted."
  @spec get_position(Ecto.UUID.t(), Ecto.UUID.t()) :: {DateTime.t(), Ecto.UUID.t()} | nil
  def get_position(buyer_id, award_id) do
    Repo.one(
      from award in AwardRecord,
        where: award.id == ^award_id and award.buyer_id == ^buyer_id,
        select: {award.awarded_at, award.id}
    )
  end

  @doc "A buyer's awards, newest first, starting after the given position."
  @spec list_awards(Ecto.UUID.t(), pos_integer(), {DateTime.t(), Ecto.UUID.t()} | nil) ::
          [Award.t()]
  def list_awards(buyer_id, limit, position) do
    AwardRecord
    |> where(buyer_id: ^buyer_id)
    |> after_position(position)
    |> order_by(desc: :awarded_at, desc: :id)
    |> limit(^limit)
    |> Repo.all()
    |> to_awards()
  end

  @spec list_awards_between(Ecto.UUID.t(), DateTime.t(), DateTime.t()) :: [Award.t()]
  def list_awards_between(buyer_id, from, to) do
    query =
      from award in AwardRecord,
        where: award.buyer_id == ^buyer_id,
        where: award.awarded_at >= ^from and award.awarded_at < ^to

    query |> Repo.all() |> to_awards()
  end

  @doc "Reversals of a buyer's awards, each with its award."
  @spec list_reversals_between(Ecto.UUID.t(), DateTime.t(), DateTime.t()) ::
          [{Reversal.t(), Award.t()}]
  def list_reversals_between(buyer_id, from, to) do
    query =
      from award in AwardRecord,
        where: award.buyer_id == ^buyer_id,
        where:
          award.id in subquery(
            from reversal in ReversalRecord,
              where: reversal.reversed_at >= ^from and reversal.reversed_at < ^to,
              select: reversal.award_id
          )

    for award <- query |> Repo.all() |> to_awards(),
        reversal <- award.reversals,
        not DateTime.before?(reversal.reversed_at, from),
        DateTime.before?(reversal.reversed_at, to) do
      {reversal, award}
    end
  end

  defp after_position(query, nil), do: query

  defp after_position(query, {awarded_at, id}) do
    where(
      query,
      [award],
      award.awarded_at < ^awarded_at or (award.awarded_at == ^awarded_at and award.id < ^id)
    )
  end

  defp to_awards(records) do
    award_ids = Enum.map(records, & &1.id)
    reversals = Repo.all(from reversal in ReversalRecord, where: reversal.award_id in ^award_ids)
    movements = Ledger.movements(Enum.map(records ++ reversals, & &1.journal_id))
    numbers = Membership.membership_numbers(Enum.map(records, & &1.member_id))

    reversals_by_award =
      reversals
      |> Enum.map(&to_reversal(&1, movements))
      |> Enum.sort_by(& &1.reversed_at, DateTime)
      |> Enum.group_by(& &1.award_id)

    for record <- records do
      movement = Map.fetch!(movements, record.journal_id)

      %Award{
        id: record.id,
        buyer_id: record.buyer_id,
        member_id: record.member_id,
        membership_number: Map.fetch!(numbers, record.member_id),
        journal_id: record.journal_id,
        points: movement.points,
        cost_cents: movement.cents,
        price_id: record.price_id,
        eur_per_point: record.eur_per_point,
        awarded_at: record.awarded_at,
        reversals: Map.get(reversals_by_award, record.id, [])
      }
    end
  end

  defp to_reversal(record, movements) do
    movement = Map.fetch!(movements, record.journal_id)

    %Reversal{
      id: record.id,
      award_id: record.award_id,
      points: movement.points,
      refund_cents: movement.cents,
      reversed_at: movement.occurred_at
    }
  end
end
