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

  @doc "A buyer that has a price and a prepaid balance."
  def funded_buyer_fixture(eur_per_point, balance_cents) do
    buyer = buyer_fixture()
    price_fixture(buyer, eur_per_point)
    {:ok, _top_up} = top_up(buyer, balance_cents)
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
