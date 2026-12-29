defmodule PointsBank.Issuance do
  @moduledoc """
  Awards points to members on behalf of buyers, and reverses those awards.

  Each operation is one database transaction that takes its locks in the order set out
  in `docs/domain-invariants.md`: idempotency key, award, buyer account, member account.
  """

  use Boundary,
    deps: [
      PointsBank.Idempotency,
      PointsBank.Ledger,
      PointsBank.Membership,
      PointsBank.Partners,
      PointsBank.Repo
    ]

  alias PointsBank.{Idempotency, Ledger, Membership, Partners, Repo}
  alias PointsBank.Issuance.{Award, AwardCommand, Exchange, Reversal, ReversalCommand, Store}
  alias PointsBank.Partners.Price

  @default_page_size 50
  @max_page_size 100

  @type idempotency_error ::
          :idempotency_key_required | :invalid_idempotency_key | :idempotency_conflict

  @type award_error ::
          idempotency_error()
          | Award.insufficient_balance()
          | :balance_limit_exceeded
          | :buyer_not_found
          | :cost_out_of_range
          | :invalid_membership_number
          | :invalid_points
          | :member_not_found
          | :no_price_in_force

  @type reversal_error ::
          idempotency_error()
          | Award.exceeds_remaining()
          | :award_not_found
          | :balance_limit_exceeded
          | :buyer_not_found
          | :invalid_points

  @doc """
  Awards points to the member with the given membership number.

  `params` contains `:membership_number`, `:points` and `:idempotency_key`. Repeating
  the call with the same key returns the original award.
  """
  @spec award_points(term(), map()) :: {:ok, Award.t()} | {:error, award_error()}
  def award_points(buyer_id, params) do
    with {:ok, buyer_prepaid} <- Ledger.fetch_buyer_account(buyer_id),
         {:ok, command} <- AwardCommand.new(buyer_prepaid.owner_id, params) do
      Repo.transact(fn ->
        case Idempotency.claim(command.request) do
          {:new, id} -> create_award(id, buyer_prepaid, command)
          {:replay, id} -> {:ok, Store.get_award!(id)}
          {:error, reason} -> {:error, reason}
        end
      end)
    end
  end

  @doc """
  Reverses some or all remaining points of an award and refunds their share of its cost.

  `params` contains `:points` and `:idempotency_key`. Repeating the call with the same
  key returns the original reversal.
  """
  @spec reverse_award(term(), term(), map()) :: {:ok, Reversal.t()} | {:error, reversal_error()}
  def reverse_award(buyer_id, award_id, params) do
    with {:ok, buyer_prepaid} <- Ledger.fetch_buyer_account(buyer_id),
         {:ok, award_id} <- cast_award_id(award_id),
         {:ok, command} <- ReversalCommand.new(buyer_prepaid.owner_id, award_id, params) do
      Repo.transact(fn ->
        case Idempotency.claim(command.request) do
          {:new, id} -> create_reversal(id, buyer_prepaid, command)
          {:replay, id} -> {:ok, Store.get_reversal!(id)}
          {:error, reason} -> {:error, reason}
        end
      end)
    end
  end

  @doc """
  Lists a buyer's awards with their reversals, newest first.

  Options are `:limit` (at most #{@max_page_size}, by default #{@default_page_size}) and
  `:cursor`, the `next_cursor` of the previous page.
  """
  @spec list_awards(term(), keyword()) ::
          {:ok, %{awards: [Award.t()], next_cursor: Ecto.UUID.t() | nil}}
          | {:error, :buyer_not_found | :invalid_page}
  def list_awards(buyer_id, options \\ []) do
    limit = options[:limit] || @default_page_size

    with {:ok, %{owner_id: buyer_id}} <- Ledger.fetch_buyer_account(buyer_id),
         :ok <- check_page_size(limit),
         {:ok, position} <- find_position(buyer_id, options[:cursor]) do
      # One extra award shows whether there is another page.
      {awards, rest} = buyer_id |> Store.list_awards(limit + 1, position) |> Enum.split(limit)

      {:ok, %{awards: awards, next_cursor: if(rest != [], do: List.last(awards).id)}}
    end
  end

  @doc """
  The awards a buyer made, and the reversals it made, from one moment until right before
  another.

  Each reversal comes with its award, which can be older. The order is unspecified.
  """
  @spec list_activity(Ecto.UUID.t(), DateTime.t(), DateTime.t()) :: %{
          awards: [Award.t()],
          reversals: [{Reversal.t(), Award.t()}]
        }
  def list_activity(buyer_id, from, to) do
    %{
      awards: Store.list_awards_between(buyer_id, from, to),
      reversals: Store.list_reversals_between(buyer_id, from, to)
    }
  end

  @doc "The points of an award that have not been reversed."
  @spec remaining_points(Award.t()) :: non_neg_integer()
  defdelegate remaining_points(award), to: Award

  defp create_award(award_id, buyer_prepaid, command) do
    with {:ok, member} <- Membership.resolve(command.membership_number),
         {:ok, member_points} <- Ledger.fetch_member_account(member.id),
         locked = Ledger.lock_accounts([buyer_prepaid, member_points]),
         {:ok, price} <- Partners.price_in_force(buyer_prepaid.owner_id, locked.locked_at),
         {:ok, cost} <- Price.cost(price, command.points),
         :ok <- Award.check_funds(cost, locked.balances[buyer_prepaid.id]),
         accounts = exchange_accounts(buyer_prepaid, member_points),
         {:ok, journal} <- Exchange.award_journal(accounts, cost, command.points),
         {:ok, posted} <- Ledger.post(journal, locked) do
      Store.insert_award(%{
        id: award_id,
        buyer_id: buyer_prepaid.owner_id,
        member_id: member.id,
        journal_id: posted.id,
        price_id: price.id,
        eur_per_point: price.eur_per_point,
        awarded_at: posted.occurred_at
      })

      {:ok, Store.get_award!(award_id)}
    end
  end

  defp create_reversal(reversal_id, buyer_prepaid, command) do
    with {:ok, reference} <- Store.lock_award(buyer_prepaid.owner_id, command.award_id),
         {:ok, member_points} <- Ledger.fetch_member_account(reference.member_id),
         locked = Ledger.lock_accounts([buyer_prepaid, member_points]),
         # Read only now, so that it includes every reversal committed before the locks.
         award = Store.get_award!(reference.id),
         {:ok, refund} <- Award.refund(award, command.points),
         accounts = exchange_accounts(buyer_prepaid, member_points),
         {:ok, journal} <-
           Exchange.reversal_journal(accounts, refund, command.points, award.journal_id),
         {:ok, posted} <- Ledger.post(journal, locked) do
      Store.insert_reversal(%{
        id: reversal_id,
        award_id: award.id,
        journal_id: posted.id,
        reversed_at: posted.occurred_at
      })

      {:ok, Store.get_reversal!(reversal_id)}
    end
  end

  defp exchange_accounts(buyer_prepaid, member_points) do
    %Exchange{
      buyer_prepaid: buyer_prepaid,
      member_obligation: Ledger.programme_account(:member_obligation),
      points_issued: Ledger.programme_account(:points_issued),
      member_points: member_points
    }
  end

  defp cast_award_id(award_id) do
    with :error <- Ecto.UUID.cast(award_id), do: {:error, :award_not_found}
  end

  defp check_page_size(limit) when is_integer(limit) and limit in 1..@max_page_size, do: :ok
  defp check_page_size(_limit), do: {:error, :invalid_page}

  defp find_position(_buyer_id, nil), do: {:ok, nil}

  defp find_position(buyer_id, cursor) do
    with {:ok, award_id} <- Ecto.UUID.cast(cursor),
         {_awarded_at, _id} = position <- Store.get_position(buyer_id, award_id) do
      {:ok, position}
    else
      _ -> {:error, :invalid_page}
    end
  end
end
