defmodule PointsBank.Ledger do
  @moduledoc """
  The immutable double-entry ledger, and the source of truth for every balance.

  This module is the only way to write to the ledger. Every buyer and member account
  also has a stored balance, which `post/3` updates in the same transaction as the
  postings it is derived from.
  """

  use Boundary,
    deps: [PointsBank.Idempotency, PointsBank.Repo],
    exports: [Account, Journal, MonetaryAmount, PointsQuantity, Posting]

  alias PointsBank.Idempotency
  alias PointsBank.Idempotency.Request
  alias PointsBank.Ledger.{Account, IntegrityCheck, Journal, Store, TopUp}
  alias PointsBank.Repo

  @type locked_accounts :: %{
          locked_at: DateTime.t(),
          balances: %{Ecto.UUID.t() => non_neg_integer()}
        }

  @type movement :: %{
          occurred_at: DateTime.t(),
          cents: non_neg_integer(),
          points: non_neg_integer()
        }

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

  @type integrity_report :: IntegrityCheck.report()
  @type integrity_discrepancy :: IntegrityCheck.discrepancy()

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

  The amount must be a positive integer number of cents. Repeating the call with the
  same idempotency key returns the original top-up.
  """
  @spec top_up(term(), term(), term()) ::
          {:ok, top_up()}
          | {:error,
             :buyer_not_found
             | :invalid_amount
             | :balance_limit_exceeded
             | :idempotency_key_required
             | :invalid_idempotency_key
             | :idempotency_conflict}
  def top_up(buyer_id, amount_cents, idempotency_key) do
    with {:ok, buyer_prepaid} <- fetch_buyer_account(buyer_id),
         programme_cash = programme_account(:programme_cash),
         {:ok, journal} <- TopUp.journal(programme_cash, buyer_prepaid, amount_cents),
         {:ok, request} <-
           Request.new(buyer_prepaid.owner_id, :top_up, idempotency_key,
             amount_cents: amount_cents
           ) do
      Repo.transact(fn ->
        case Idempotency.claim(request) do
          {:new, id} -> create_top_up(id, buyer_prepaid, journal)
          {:replay, id} -> {:ok, load_top_up(id, buyer_prepaid)}
          {:error, reason} -> {:error, reason}
        end
      end)
    end
  end

  @doc """
  Locks the balances of buyer and member accounts until the transaction ends, and reads
  the time.

  Any journal that affects these accounts must wait. The time returned is therefore
  later than that of every journal already posted to them, and earlier than that of
  every one still to come. Use it for whatever has to agree with the journal, such as
  the price of an award.

  The time is never earlier than the end of a closed period, even if the clock of the
  database is set back.

  Lock all accounts of an operation in one call, which takes them in a fixed order.
  """
  @spec lock_accounts([Account.t()]) :: locked_accounts()
  def lock_accounts(accounts) do
    require_transaction!("lock_accounts/1")
    locked = accounts |> Enum.map(& &1.id) |> Store.lock_balances()
    closed_until = for %{closed_until: %DateTime{} = until} <- locked, do: until

    %{
      locked_at: Enum.max([Store.database_time() | closed_until], DateTime),
      balances: Map.new(locked, &{&1.account_id, &1.balance})
    }
  end

  @doc """
  A moment before which the journals of an account can no longer change.

  It waits for journals in progress. Every journal dated earlier than the result has been
  committed, and every later one will be dated at or after it. A read that stops there
  gives the same answer whenever it is repeated.
  """
  @spec settled_until(Account.t()) :: DateTime.t()
  def settled_until(account) do
    {:ok, locked_at} = Repo.transact(fn -> {:ok, lock_accounts([account]).locked_at} end)
    locked_at
  end

  @doc """
  Closes an account up to a moment that has passed: PostgreSQL then rejects any posting
  to it that is dated earlier.

  `locked` must come from `lock_accounts/1` in the same transaction.
  """
  @spec close_until(Account.t(), DateTime.t(), locked_accounts()) :: :ok
  def close_until(account, until, locked) do
    require_transaction!("close_until/3")

    if DateTime.after?(until, locked.locked_at) do
      raise ArgumentError, "an account cannot be closed until a moment in the future"
    end

    Store.close_until(account.id, until)
  end

  @doc """
  Writes a journal dated at the time of the lock, and updates the balances it affects.

  `locked` must come from `lock_accounts/1` in the same transaction and cover every
  buyer and member account in the journal. On an error nothing has been written.
  """
  @spec post(Journal.t(), locked_accounts(), Ecto.UUID.t()) ::
          {:ok, posted_journal()} | {:error, :insufficient_balance | :balance_limit_exceeded}
  def post(%Journal{} = journal, locked, journal_id \\ Ecto.UUID.generate()) do
    require_transaction!("post/3")
    changes = Journal.owned_balance_changes(journal)

    with {:ok, balances} <- apply_changes(locked.balances, changes) do
      :ok = Store.insert_journal(journal_id, journal, locked.locked_at)
      :ok = Store.change_balances(changes)

      {:ok, %{id: journal_id, occurred_at: locked.locked_at, balances: balances}}
    end
  end

  @doc """
  What each journal moved between accounts, in cents and in points, by journal ID.

  This is where the amounts of awards and reversals come from.
  """
  @spec movements([Ecto.UUID.t()]) :: %{Ecto.UUID.t() => movement()}
  def movements(journal_ids) do
    Map.new(Store.list_movements(journal_ids), &Map.pop!(&1, :journal_id))
  end

  @doc "The balance of a buyer or member account right before a moment, from its postings."
  @spec balance_before(Account.t(), DateTime.t()) :: non_neg_integer()
  def balance_before(account, at), do: Store.balance_before(account, at)

  @doc "The top-ups of a buyer's account from one moment until right before another."
  @spec list_top_ups(Account.t(), DateTime.t(), DateTime.t()) :: [
          %{id: Ecto.UUID.t(), amount_cents: pos_integer(), occurred_at: DateTime.t()}
        ]
  def list_top_ups(account, from, to), do: Store.list_top_ups(account, from, to)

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

  @doc """
  Checks the whole ledger, without relying on the constraints that protect it, and
  changes nothing.

  All checks read one snapshot, so journals can be posted meanwhile. It cannot be called
  inside a transaction.
  """
  @spec check_integrity() :: integrity_report()
  def check_integrity, do: Repo.snapshot(&IntegrityCheck.run/0)

  @doc "Recomputes every stored balance from the postings. Posting waits until it ends."
  @spec rebuild_balances() :: :ok
  def rebuild_balances do
    {:ok, :ok} = Repo.transact(fn -> {:ok, Store.rebuild_balances()} end)
    :ok
  end

  defp create_top_up(id, buyer_prepaid, journal) do
    locked = lock_accounts([buyer_prepaid])

    with {:ok, _posted} <- post(journal, locked, id), do: {:ok, load_top_up(id, buyer_prepaid)}
  end

  defp load_top_up(id, buyer_prepaid) do
    %{^id => movement} = movements([id])

    %{
      id: id,
      buyer_id: buyer_prepaid.owner_id,
      amount_cents: movement.cents,
      occurred_at: movement.occurred_at,
      balance_cents: Store.balance_at(buyer_prepaid, movement.occurred_at)
    }
  end

  defp require_transaction!(function) do
    if not Repo.in_transaction?() do
      raise "PointsBank.Ledger.#{function} must be called inside a transaction"
    end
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
