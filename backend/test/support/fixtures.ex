defmodule PointsBank.Fixtures do
  @moduledoc """
  Domain data for tests, created through the public context functions unless noted.
  """

  use Boundary, top_level?: true, check: [in: false, out: false]

  alias PointsBank.{Issuance, Ledger, Membership, Partners, Repo}
  alias PointsBank.Issuance.Exchange
  alias PointsBank.Ledger.{MonetaryAmount, PointsQuantity}
  alias PointsBank.Partners.PriceRecord

  @long_ago ~U[2020-01-01 00:00:00.000000Z]

  def unique_key, do: Ecto.UUID.generate()

  def buyer_fixture(name \\ "Alpine Hotels") do
    {:ok, buyer} = Partners.register_buyer(name, "accounts@buyer.example")
    buyer
  end

  def member_fixture(membership_number \\ unique_membership_number()) do
    {:ok, member} = Membership.enroll_member(membership_number)
    member
  end

  def unique_membership_number do
    "M" <> String.pad_leading("#{System.unique_integer([:positive])}", 9, "0")
  end

  @doc "Inserts a price directly, because prices cannot be scheduled for the past."
  def price_fixture(buyer, eur_per_point, effective_from \\ @long_ago) do
    Repo.insert!(%PriceRecord{
      id: Ecto.UUID.generate(),
      buyer_id: buyer.id,
      eur_per_point: Decimal.new(eur_per_point),
      effective_from: effective_from
    })
  end

  @doc "A buyer that has a price and a prepaid balance, topped up now or in the past."
  def funded_buyer_fixture(eur_per_point, balance_cents, topped_up_at \\ nil) do
    buyer = buyer_fixture()
    price_fixture(buyer, eur_per_point)
    {:ok, top_up} = top_up(buyer, balance_cents)
    if topped_up_at, do: backdate(top_up, topped_up_at)
    buyer
  end

  def top_up(buyer, amount_cents), do: Ledger.top_up(buyer.id, amount_cents, unique_key())

  def award(buyer, member, points, key \\ unique_key()) do
    Issuance.award_points(buyer.id, %{
      membership_number: member.membership_number,
      points: points,
      idempotency_key: key
    })
  end

  def award_fixture(buyer, member, points) do
    {:ok, award} = award(buyer, member, points)
    award
  end

  def reverse(award, points, key \\ unique_key()) do
    Issuance.reverse_award(award.buyer_id, award.id, %{points: points, idempotency_key: key})
  end

  @doc """
  Moves a top-up, award or reversal to a moment in the past, which no public function
  allows. Returns the record with its new time.
  """
  def backdate(record, at) do
    {journal_id, field} =
      case record do
        %{awarded_at: _} -> {record.journal_id, :awarded_at}
        %{reversed_at: _} -> {reversal_journal_id(record.id), :reversed_at}
        %{amount_cents: _} -> {record.id, :occurred_at}
      end

    without_triggers(fn ->
      for sql <- [
            "UPDATE ledger_journals SET occurred_at = $1 WHERE id = $2",
            "UPDATE awards SET awarded_at = $1 WHERE journal_id = $2",
            "UPDATE reversals SET reversed_at = $1 WHERE journal_id = $2"
          ] do
        Repo.query!(sql, [at, Ecto.UUID.dump!(journal_id)])
      end
    end)

    Map.replace!(record, field, at)
  end

  @doc "Runs a function while PostgreSQL enforces neither triggers nor foreign keys."
  def without_triggers(fun) do
    {:ok, result} =
      Repo.transact(fn ->
        Repo.query!("SET LOCAL session_replication_role = replica")
        result = fun.()
        Repo.query!("SET LOCAL session_replication_role = origin")
        {:ok, result}
      end)

    result
  end

  defp reversal_journal_id(id) do
    %{rows: [[journal_id]]} =
      Repo.query!("SELECT journal_id FROM reversals WHERE id = $1", [Ecto.UUID.dump!(id)])

    Ecto.UUID.load!(journal_id)
  end

  @doc "Posts only the journal of an award with a given cost, without an award record."
  def post_award(buyer, member, cents, points) do
    Repo.transact(fn ->
      {:ok, buyer_prepaid} = Ledger.fetch_buyer_account(buyer.id)
      {:ok, member_points} = Ledger.fetch_member_account(member.id)

      accounts = %Exchange{
        buyer_prepaid: buyer_prepaid,
        member_obligation: Ledger.programme_account(:member_obligation),
        points_issued: Ledger.programme_account(:points_issued),
        member_points: member_points
      }

      {:ok, amount} = MonetaryAmount.new(cents)
      {:ok, quantity} = PointsQuantity.new(points)
      {:ok, journal} = Exchange.award_journal(accounts, amount, quantity)

      Ledger.post(journal, Ledger.lock_accounts([buyer_prepaid, member_points]))
    end)
  end
end
