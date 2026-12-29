defmodule PointsBank.Ledger.Store do
  @moduledoc """
  Reads and writes the ledger tables. It holds no business rules.
  """

  import Ecto.Query

  alias PointsBank.Ledger.{Account, Journal, Posting}
  alias PointsBank.Ledger.Schemas.{AccountRecord, BalanceRecord, JournalRecord, PostingRecord}
  alias PointsBank.Repo

  @spec insert_owned_account(Account.t()) :: :ok | {:error, :account_already_open}
  def insert_owned_account(%Account{} = account) do
    record = %AccountRecord{
      id: account.id,
      type: account.type,
      unit: Account.unit(account),
      owner_id: account.owner_id
    }

    changeset =
      record
      |> Ecto.Changeset.change()
      |> Ecto.Changeset.unique_constraint([:type, :owner_id])

    case Repo.insert(changeset) do
      {:ok, _record} ->
        Repo.insert!(%BalanceRecord{account_id: account.id, balance: 0})
        :ok

      {:error, _changeset} ->
        {:error, :account_already_open}
    end
  end

  @spec get_programme_account!(Account.type()) :: Account.t()
  def get_programme_account!(type) do
    AccountRecord
    |> where([account], account.type == ^type and is_nil(account.owner_id))
    |> Repo.one!()
    |> to_account()
  end

  @spec get_owned_account(Account.type(), Ecto.UUID.t()) :: Account.t() | nil
  def get_owned_account(type, owner_id) do
    case Repo.get_by(AccountRecord, type: type, owner_id: owner_id) do
      nil -> nil
      record -> to_account(record)
    end
  end

  @spec get_balance(Account.type(), Ecto.UUID.t()) :: non_neg_integer() | nil
  def get_balance(type, owner_id) do
    Repo.one(
      from balance in BalanceRecord,
        join: account in AccountRecord,
        on: account.id == balance.account_id,
        where: account.type == ^type and account.owner_id == ^owner_id,
        select: balance.balance
    )
  end

  @doc """
  Locks the balances of the given accounts until the transaction ends.

  Ordering by type takes buyer accounts before member accounts. Every writer uses
  this order, which rules out deadlocks between them.
  """
  @spec lock_balances([Ecto.UUID.t()]) :: %{Ecto.UUID.t() => non_neg_integer()}
  def lock_balances(account_ids) do
    query =
      from balance in BalanceRecord,
        join: account in AccountRecord,
        on: account.id == balance.account_id,
        where: balance.account_id in ^account_ids,
        order_by: [asc: account.type, asc: account.id],
        lock: fragment("FOR UPDATE OF ?", balance),
        select: {balance.account_id, balance.balance}

    query |> Repo.all() |> Map.new()
  end

  @spec database_time() :: DateTime.t()
  def database_time do
    %{rows: [[time]]} = Repo.query!("SELECT clock_timestamp()")
    time
  end

  @spec insert_journal(Journal.t(), DateTime.t()) :: Ecto.UUID.t()
  def insert_journal(%Journal{} = journal, occurred_at) do
    %{id: journal_id} = Repo.insert!(%JournalRecord{kind: journal.kind, occurred_at: occurred_at})

    postings =
      for posting <- journal.postings do
        %{
          journal_id: journal_id,
          account_id: posting.account.id,
          unit: Posting.unit(posting),
          direction: posting.direction,
          amount: Posting.quantity(posting)
        }
      end

    Repo.insert_all(PostingRecord, postings)
    journal_id
  end

  @spec update_balances(%{Ecto.UUID.t() => non_neg_integer()}) :: :ok
  def update_balances(balances) do
    for {account_id, balance} <- balances do
      {1, _} =
        BalanceRecord
        |> where(account_id: ^account_id)
        |> Repo.update_all(set: [balance: balance])
    end

    :ok
  end

  @doc "Accounts whose stored balance is missing or differs from their postings."
  @spec list_balance_discrepancies() :: [
          %{account: Account.t(), stored: integer() | nil, derived: integer()}
        ]
  def list_balance_discrepancies do
    query =
      from account in AccountRecord,
        join: derived in subquery(derived_balances()),
        on: derived.account_id == account.id,
        left_join: stored in BalanceRecord,
        on: stored.account_id == account.id,
        where: fragment("? IS DISTINCT FROM ?", stored.balance, derived.balance),
        order_by: [asc: account.type, asc: account.id],
        select: {account, stored.balance, derived.balance}

    for {record, stored, derived} <- Repo.all(query) do
      %{account: to_account(record), stored: stored, derived: derived}
    end
  end

  @doc """
  Replaces every stored balance with the one derived from the postings.

  The table lock waits for journals in progress and holds back new ones, including
  those of accounts opened meanwhile. Balances can still be read.
  """
  @spec rebuild_balances() :: :ok
  def rebuild_balances do
    Repo.query!("LOCK TABLE ledger_account_balances IN EXCLUSIVE MODE")

    Repo.insert_all(BalanceRecord, derived_balances(),
      on_conflict: {:replace, [:balance]},
      conflict_target: :account_id
    )

    :ok
  end

  # Buyer and member accounts are liabilities, so credits increase their balance.
  defp derived_balances do
    from account in AccountRecord,
      left_join: posting in PostingRecord,
      on: posting.account_id == account.id,
      where: not is_nil(account.owner_id),
      group_by: account.id,
      select: %{
        account_id: account.id,
        balance:
          fragment(
            "coalesce(sum(CASE ? WHEN 'credit' THEN ? ELSE -? END), 0)::bigint",
            posting.direction,
            posting.amount,
            posting.amount
          )
      }
  end

  defp to_account(%AccountRecord{} = record) do
    %Account{id: record.id, type: record.type, owner_id: record.owner_id}
  end
end
