defmodule PointsBank.Ledger.Store do
  @moduledoc """
  Reads and writes the ledger tables. It holds no business rules.
  """

  import Ecto.Query

  alias PointsBank.Ledger.{Account, Journal, Posting}
  alias PointsBank.Ledger.Schemas.{AccountRecord, BalanceRecord, JournalRecord, PostingRecord}
  alias PointsBank.Repo

  # Buyer and member accounts are liabilities, so credits increase their balance.
  defmacrop credit_balance(posting) do
    quote do
      fragment(
        "coalesce(sum(CASE ? WHEN 'credit' THEN ? ELSE -? END), 0)::bigint",
        unquote(posting).direction,
        unquote(posting).amount,
        unquote(posting).amount
      )
    end
  end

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
  @spec lock_balances([Ecto.UUID.t()]) :: [
          %{
            account_id: Ecto.UUID.t(),
            balance: non_neg_integer(),
            closed_until: DateTime.t() | nil
          }
        ]
  def lock_balances(account_ids) do
    query =
      from balance in BalanceRecord,
        join: account in AccountRecord,
        on: account.id == balance.account_id,
        where: balance.account_id in ^account_ids,
        order_by: [asc: account.type, asc: account.id],
        lock: fragment("FOR UPDATE OF ?", balance),
        select: map(balance, [:account_id, :balance, :closed_until])

    Repo.all(query)
  end

  @doc "Closes an account up to a moment, unless it is already closed for longer."
  @spec close_until(Ecto.UUID.t(), DateTime.t()) :: :ok
  def close_until(account_id, until) do
    Repo.update_all(
      from(balance in BalanceRecord,
        where: balance.account_id == ^account_id,
        where: is_nil(balance.closed_until) or balance.closed_until < ^until
      ),
      set: [closed_until: until]
    )

    :ok
  end

  @spec database_time() :: DateTime.t()
  def database_time do
    %{rows: [[time]]} = Repo.query!("SELECT clock_timestamp()")
    time
  end

  @spec insert_journal(Ecto.UUID.t(), Journal.t(), DateTime.t()) :: :ok
  def insert_journal(journal_id, %Journal{} = journal, occurred_at) do
    Repo.insert!(%JournalRecord{
      id: journal_id,
      kind: journal.kind,
      occurred_at: occurred_at,
      reverses_journal_id: journal.reverses_journal_id
    })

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
    :ok
  end

  @doc """
  Adds a change to each stored balance.

  Adding, not replacing, means that an update cannot be lost even if a caller fails to
  lock the balances first.
  """
  @spec change_balances(%{Ecto.UUID.t() => integer()}) :: :ok
  def change_balances(changes) do
    for {account_id, change} <- changes do
      {1, _} =
        BalanceRecord
        |> where(account_id: ^account_id)
        |> Repo.update_all(inc: [balance: change])
    end

    :ok
  end

  @doc "The time of each journal and the cents and points it moved."
  @spec list_movements([Ecto.UUID.t()]) :: [
          %{
            journal_id: Ecto.UUID.t(),
            occurred_at: DateTime.t(),
            cents: non_neg_integer(),
            points: non_neg_integer()
          }
        ]
  def list_movements(journal_ids) do
    # Debits equal credits, so the debits alone are what the journal moved.
    Repo.all(
      from journal in JournalRecord,
        join: posting in PostingRecord,
        on: posting.journal_id == journal.id and posting.direction == :debit,
        where: journal.id in ^journal_ids,
        group_by: journal.id,
        select: %{
          journal_id: journal.id,
          occurred_at: journal.occurred_at,
          cents:
            posting.amount
            |> sum()
            |> filter(posting.unit == :eur_cents)
            |> coalesce(0)
            |> type(:integer),
          points:
            posting.amount
            |> sum()
            |> filter(posting.unit == :points)
            |> coalesce(0)
            |> type(:integer)
        }
    )
  end

  @doc "An account's balance right after everything up to a moment, from its postings."
  @spec balance_at(Account.t(), DateTime.t()) :: non_neg_integer()
  def balance_at(account, at) do
    account |> postings() |> where([journal: j], j.occurred_at <= ^at) |> sum_balance()
  end

  @doc "An account's balance right before a moment, from its postings."
  @spec balance_before(Account.t(), DateTime.t()) :: non_neg_integer()
  def balance_before(account, at) do
    account |> postings() |> where([journal: j], j.occurred_at < ^at) |> sum_balance()
  end

  @spec list_top_ups(Account.t(), DateTime.t(), DateTime.t()) :: [
          %{id: Ecto.UUID.t(), amount_cents: pos_integer(), occurred_at: DateTime.t()}
        ]
  def list_top_ups(account, from, to) do
    account
    |> postings()
    |> where([journal: j], j.kind == :top_up and j.occurred_at >= ^from and j.occurred_at < ^to)
    |> select([p, journal: j], %{id: j.id, amount_cents: p.amount, occurred_at: j.occurred_at})
    |> Repo.all()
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

  defp postings(%Account{id: account_id}) do
    from posting in PostingRecord,
      join: journal in JournalRecord,
      as: :journal,
      on: journal.id == posting.journal_id,
      where: posting.account_id == ^account_id
  end

  defp sum_balance(query), do: query |> select([posting], credit_balance(posting)) |> Repo.one!()

  defp derived_balances do
    from account in AccountRecord,
      left_join: posting in PostingRecord,
      on: posting.account_id == account.id,
      where: not is_nil(account.owner_id),
      group_by: account.id,
      select: %{account_id: account.id, balance: credit_balance(posting)}
  end

  defp to_account(%AccountRecord{} = record) do
    %Account{id: record.id, type: record.type, owner_id: record.owner_id}
  end
end
