defmodule PointsBank.Ledger do
  @moduledoc """
  The immutable double-entry ledger, and the source of truth for every balance.

  This module is the only way to write to the ledger. Every buyer and member account
  also has a stored balance, which `post/1` updates in the same transaction as the
  postings it is derived from.
  """

  use Boundary,
    deps: [PointsBank.Repo],
    exports: [Account, Journal, MonetaryAmount, PointsQuantity, Posting]

  alias PointsBank.Ledger.{Account, Journal, Store, TopUp}
  alias PointsBank.Repo

  @type posted_journal :: %{
          id: Ecto.UUID.t(),
          occurred_at: DateTime.t(),
          balances: %{Ecto.UUID.t() => non_neg_integer()}
        }

  @type top_up :: %{
          id: Ecto.UUID.t(),
          buyer_id: Ecto.UUID.t(),
          amount_cents: pos_integer(),
          occurred_at: DateTime.t(),
          balance_cents: non_neg_integer()
        }

  @type discrepancy :: %{
          account: Account.t(),
          stored: integer() | nil,
          derived: integer()
        }

  @doc "Opens the prepaid account of a new buyer."
  @spec open_buyer_account(Ecto.UUID.t()) :: :ok | {:error, :account_already_open}
  def open_buyer_account(buyer_id), do: open_account(:buyer_prepaid, buyer_id)

  @doc "Opens the points account of a new member."
  @spec open_member_account(Ecto.UUID.t()) :: :ok | {:error, :account_already_open}
  def open_member_account(member_id), do: open_account(:member_points, member_id)

  @spec fetch_buyer_account(term()) :: {:ok, Account.t()} | {:error, :buyer_not_found}
  def fetch_buyer_account(buyer_id) do
    find_owned(buyer_id, &Store.get_owned_account(:buyer_prepaid, &1), :buyer_not_found)
  end

  @spec fetch_member_account(term()) :: {:ok, Account.t()} | {:error, :member_not_found}
  def fetch_member_account(member_id) do
    find_owned(member_id, &Store.get_owned_account(:member_points, &1), :member_not_found)
  end

  @doc "Returns one of the accounts that belong to the programme itself."
  @spec programme_account(:programme_cash | :member_obligation | :points_issued) :: Account.t()
  def programme_account(type), do: Store.get_programme_account!(type)

  @doc """
  Records funds already received from a buyer.

  The amount must be a positive integer number of cents.
  """
  @spec top_up(term(), term()) ::
          {:ok, top_up()}
          | {:error, :buyer_not_found | :invalid_amount | :balance_limit_exceeded}
  def top_up(buyer_id, amount_cents) do
    Repo.transact(fn ->
      with {:ok, buyer_prepaid} <- fetch_buyer_account(buyer_id),
           programme_cash = programme_account(:programme_cash),
           {:ok, journal} <- TopUp.journal(programme_cash, buyer_prepaid, amount_cents),
           {:ok, posted} <- post(journal) do
        {:ok,
         %{
           id: posted.id,
           buyer_id: buyer_prepaid.owner_id,
           amount_cents: amount_cents,
           occurred_at: posted.occurred_at,
           balance_cents: posted.balances[buyer_prepaid.id]
         }}
      end
    end)
  end

  @doc """
  Writes a journal and updates the balances it affects.

  Must run inside the caller's transaction, so that the journal commits together with
  whatever caused it. On an error nothing has been written.
  """
  @spec post(Journal.t()) ::
          {:ok, posted_journal()} | {:error, :insufficient_balance | :balance_limit_exceeded}
  def post(%Journal{} = journal) do
    if not Repo.in_transaction?() do
      raise "PointsBank.Ledger.post/1 must be called inside a transaction"
    end

    changes = Journal.owned_balance_changes(journal)
    balances = changes |> Map.keys() |> Store.lock_balances()

    with {:ok, new_balances} <- apply_changes(balances, changes) do
      # Read after locking, so that journals of one buyer are dated in commit order.
      occurred_at = Store.database_time()
      journal_id = Store.insert_journal(journal, occurred_at)
      :ok = Store.update_balances(new_balances)

      {:ok, %{id: journal_id, occurred_at: occurred_at, balances: new_balances}}
    end
  end

  @doc "A buyer's prepaid balance in cents."
  @spec prepaid_balance(term()) :: {:ok, non_neg_integer()} | {:error, :buyer_not_found}
  def prepaid_balance(buyer_id) do
    find_owned(buyer_id, &Store.get_balance(:buyer_prepaid, &1), :buyer_not_found)
  end

  @doc "A member's points balance."
  @spec points_balance(term()) :: {:ok, non_neg_integer()} | {:error, :member_not_found}
  def points_balance(member_id) do
    find_owned(member_id, &Store.get_balance(:member_points, &1), :member_not_found)
  end

  @doc """
  Compares every stored balance with its postings and returns those that differ.

  It reads a single snapshot, so it is correct while journals are being posted.
  """
  @spec list_balance_discrepancies() :: [discrepancy()]
  def list_balance_discrepancies, do: Store.list_balance_discrepancies()

  @doc "Recomputes every stored balance from the postings. Posting waits until it ends."
  @spec rebuild_balances() :: :ok
  def rebuild_balances do
    {:ok, :ok} = Repo.transact(fn -> {:ok, Store.rebuild_balances()} end)
    :ok
  end

  defp open_account(type, owner_id) do
    account = %Account{id: Ecto.UUID.generate(), type: type, owner_id: owner_id}

    with {:ok, :ok} <-
           Repo.transact(fn ->
             with :ok <- Store.insert_owned_account(account), do: {:ok, :ok}
           end) do
      :ok
    end
  end

  # Owner IDs can come straight from a URL, so a malformed one is simply not found.
  defp find_owned(owner_id, find, not_found) do
    with {:ok, owner_id} <- Ecto.UUID.cast(owner_id),
         found when not is_nil(found) <- find.(owner_id) do
      {:ok, found}
    else
      _ -> {:error, not_found}
    end
  end

  defp apply_changes(balances, changes) do
    Enum.reduce_while(changes, {:ok, %{}}, fn {account_id, change}, {:ok, new_balances} ->
      case Account.change_balance(Map.fetch!(balances, account_id), change) do
        {:ok, balance} -> {:cont, {:ok, Map.put(new_balances, account_id, balance)}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end
end
