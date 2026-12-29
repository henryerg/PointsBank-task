defmodule PointsBank.Repo.Migrations.CreateLedger do
  use Ecto.Migration

  # The largest integer that JavaScript represents exactly (2^53 - 1).
  @max_safe_integer 9_007_199_254_740_991

  @append_only_tables ~w(ledger_accounts ledger_journals ledger_postings)

  def up do
    create_accounts()
    create_journals()
    create_postings()
    create_balances()

    Enum.each(@append_only_tables, &make_append_only/1)
    require_balanced_journals()
    seal_committed_journals()
  end

  def down do
    drop table(:ledger_account_balances)
    drop table(:ledger_postings)
    drop table(:ledger_journals)
    drop table(:ledger_accounts)
    execute "DROP FUNCTION check_journal_is_balanced()"
    execute "DROP FUNCTION check_journal_is_open()"
  end

  defp create_accounts do
    create table(:ledger_accounts) do
      add :type, :text, null: false
      add :unit, :text, null: false
      # A buyer or a member. It has no foreign key because those tables belong to
      # other contexts.
      add :owner_id, :binary_id

      timestamps(updated_at: false, default: fragment("now()"))
    end

    create constraint(:ledger_accounts, :type_has_its_unit_and_ownership,
             check: """
             CASE type
               WHEN 'programme_cash' THEN unit = 'eur_cents' AND owner_id IS NULL
               WHEN 'member_obligation' THEN unit = 'eur_cents' AND owner_id IS NULL
               WHEN 'points_issued' THEN unit = 'points' AND owner_id IS NULL
               WHEN 'buyer_prepaid' THEN unit = 'eur_cents' AND owner_id IS NOT NULL
               WHEN 'member_points' THEN unit = 'points' AND owner_id IS NOT NULL
               ELSE false
             END
             """
           )

    create unique_index(:ledger_accounts, [:type, :owner_id], nulls_distinct: false)

    # Referenced by postings, so that a posting has the unit of its account.
    create unique_index(:ledger_accounts, [:id, :unit])

    execute """
    INSERT INTO ledger_accounts (id, type, unit) VALUES
      (gen_random_uuid(), 'programme_cash', 'eur_cents'),
      (gen_random_uuid(), 'member_obligation', 'eur_cents'),
      (gen_random_uuid(), 'points_issued', 'points')
    """
  end

  defp create_journals do
    create table(:ledger_journals) do
      add :kind, :text, null: false
      add :occurred_at, :utc_datetime_usec, null: false
      # The transaction that wrote the journal. See check_journal_is_open().
      add :transaction_id, :xid8, null: false, default: fragment("pg_current_xact_id()")
    end

    create constraint(:ledger_journals, :kind_is_known,
             check: "kind IN ('top_up', 'award', 'reversal')"
           )
  end

  defp create_postings do
    create table(:ledger_postings) do
      add :journal_id, references(:ledger_journals), null: false

      add :account_id, references(:ledger_accounts, with: [unit: :unit]), null: false

      add :unit, :text, null: false
      add :direction, :text, null: false
      add :amount, :bigint, null: false
    end

    create constraint(:ledger_postings, :direction_is_known,
             check: "direction IN ('debit', 'credit')"
           )

    create constraint(:ledger_postings, :amount_in_range,
             check: "amount BETWEEN 1 AND #{@max_safe_integer}"
           )

    create index(:ledger_postings, [:journal_id])
    create index(:ledger_postings, [:account_id])
  end

  defp create_balances do
    create table(:ledger_account_balances, primary_key: false) do
      add :account_id, references(:ledger_accounts), primary_key: true
      add :balance, :bigint, null: false
    end

    create constraint(:ledger_account_balances, :balance_in_range,
             check: "balance BETWEEN 0 AND #{@max_safe_integer}"
           )
  end

  defp make_append_only(table) do
    execute """
    CREATE TRIGGER #{table}_append_only
      BEFORE UPDATE OR DELETE OR TRUNCATE ON #{table}
      FOR EACH STATEMENT EXECUTE FUNCTION reject_change()
    """
  end

  # Runs at commit, when all postings of the journal have been written.
  defp require_balanced_journals do
    execute """
    CREATE FUNCTION check_journal_is_balanced() RETURNS trigger LANGUAGE plpgsql AS $$
    BEGIN
      IF NOT EXISTS (SELECT FROM ledger_postings WHERE journal_id = NEW.id) THEN
        RAISE EXCEPTION 'journal % has no postings', NEW.id
          USING ERRCODE = 'check_violation', CONSTRAINT = 'journal_is_balanced';
      END IF;

      IF EXISTS (
        SELECT FROM ledger_postings
        WHERE journal_id = NEW.id
        GROUP BY unit
        HAVING sum(CASE direction WHEN 'debit' THEN amount ELSE -amount END) <> 0
      ) THEN
        RAISE EXCEPTION 'journal % is not balanced', NEW.id
          USING ERRCODE = 'check_violation', CONSTRAINT = 'journal_is_balanced';
      END IF;

      RETURN NULL;
    END
    $$
    """

    execute """
    CREATE CONSTRAINT TRIGGER journal_is_balanced
      AFTER INSERT ON ledger_journals
      DEFERRABLE INITIALLY DEFERRED
      FOR EACH ROW EXECUTE FUNCTION check_journal_is_balanced()
    """
  end

  # Without this, balanced postings could be added to a committed journal and
  # change figures that were already reported.
  defp seal_committed_journals do
    execute """
    CREATE FUNCTION check_journal_is_open() RETURNS trigger LANGUAGE plpgsql AS $$
    BEGIN
      IF EXISTS (
        SELECT FROM ledger_journals
        WHERE id = NEW.journal_id AND transaction_id <> pg_current_xact_id()
      ) THEN
        RAISE EXCEPTION 'journal % is already committed', NEW.journal_id
          USING ERRCODE = 'restrict_violation';
      END IF;

      RETURN NEW;
    END
    $$
    """

    execute """
    CREATE TRIGGER journal_is_open
      BEFORE INSERT ON ledger_postings
      FOR EACH ROW EXECUTE FUNCTION check_journal_is_open()
    """
  end
end
