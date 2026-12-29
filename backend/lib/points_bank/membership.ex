defmodule PointsBank.Membership do
  @moduledoc """
  Members and their membership numbers.
  """

  use Boundary, deps: [PointsBank.Ledger, PointsBank.Repo], exports: [Member, MembershipNumber]

  import Ecto.Query

  alias PointsBank.Ledger
  alias PointsBank.Membership.{Member, MemberRecord, MembershipNumber}
  alias PointsBank.Repo

  @doc "Enrols a member and opens their points account."
  @spec enroll_member(term()) ::
          {:ok, Member.t()} | {:error, :invalid_membership_number | :membership_number_taken}
  def enroll_member(membership_number) do
    with {:ok, number} <- MembershipNumber.parse(membership_number) do
      Repo.transact(fn ->
        with {:ok, member} <- insert_member(number) do
          :ok = Ledger.open_member_account(member.id)
          {:ok, member}
        end
      end)
    end
  end

  @doc "Finds a member by membership number. A malformed number is simply not found."
  @spec resolve(term()) :: {:ok, Member.t()} | {:error, :member_not_found}
  def resolve(membership_number) do
    with {:ok, number} <- MembershipNumber.parse(membership_number),
         %MemberRecord{} = record <- Repo.get_by(MemberRecord, membership_number: number) do
      {:ok, to_member(record)}
    else
      _ -> {:error, :member_not_found}
    end
  end

  @doc "The membership numbers of the given members, by member ID."
  @spec membership_numbers([Ecto.UUID.t()]) :: %{Ecto.UUID.t() => String.t()}
  def membership_numbers(member_ids) do
    query =
      from member in MemberRecord,
        where: member.id in ^member_ids,
        select: {member.id, member.membership_number}

    query |> Repo.all() |> Map.new()
  end

  defp insert_member(number) do
    changeset =
      %MemberRecord{membership_number: number}
      |> Ecto.Changeset.change()
      |> Ecto.Changeset.unique_constraint(:membership_number)

    case Repo.insert(changeset) do
      {:ok, record} -> {:ok, to_member(record)}
      {:error, _changeset} -> {:error, :membership_number_taken}
    end
  end

  defp to_member(%MemberRecord{} = record) do
    %Member{id: record.id, membership_number: record.membership_number}
  end
end
