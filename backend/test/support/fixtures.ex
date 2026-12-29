defmodule PointsBank.Fixtures do
  @moduledoc """
  Domain data for tests, created through the public context functions.
  """

  use Boundary, top_level?: true, check: [in: false, out: false]

  alias PointsBank.{Ledger, Membership, Partners, Repo}
  alias PointsBank.Ledger.{Journal, MonetaryAmount, PointsQuantity, Posting}

  def buyer_fixture(name \\ "Alpine Hotels") do
    {:ok, buyer} = Partners.register_buyer(name)
    buyer
  end

  def member_fixture(membership_number \\ unique_membership_number()) do
    {:ok, member} = Membership.enroll_member(membership_number)
    member
  end

  def unique_membership_number do
    "M" <> String.pad_leading("#{System.unique_integer([:positive])}", 9, "0")
  end

  @doc "Posts the journal of an award: value and points move from the buyer to the member."
  def post_award(buyer, member, cents, points),
    do: post_exchange(:award, buyer, member, cents, points)

  @doc "Posts the journal of a reversal, the mirror image of an award."
  def post_reversal(buyer, member, cents, points),
    do: post_exchange(:reversal, buyer, member, cents, points)

  defp post_exchange(kind, buyer, member, cents, points) do
    {:ok, prepaid} = Ledger.fetch_buyer_account(buyer.id)
    {:ok, member_points} = Ledger.fetch_member_account(member.id)
    obligation = Ledger.programme_account(:member_obligation)
    issued = Ledger.programme_account(:points_issued)
    {:ok, amount} = MonetaryAmount.new(cents)
    {:ok, quantity} = PointsQuantity.new(points)

    {:ok, eur} = transfer(kind, prepaid, obligation, amount)
    {:ok, points} = transfer(kind, issued, member_points, quantity)
    {:ok, journal} = Journal.new(kind, eur ++ points)

    Repo.transact(fn -> Ledger.post(journal) end)
  end

  defp transfer(:award, from, to, amount), do: Posting.transfer(from, to, amount)
  defp transfer(:reversal, from, to, amount), do: Posting.transfer(to, from, amount)
end
