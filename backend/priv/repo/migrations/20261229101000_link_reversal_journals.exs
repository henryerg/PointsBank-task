defmodule PointsBank.Repo.Migrations.LinkReversalJournals do
  use Ecto.Migration

  def change do
    alter table(:ledger_journals) do
      add :reverses_journal_id, references(:ledger_journals)
    end

    create constraint(:ledger_journals, :only_reversals_reference_a_journal,
             check: "(kind = 'reversal') = (reverses_journal_id IS NOT NULL)"
           )

    create index(:ledger_journals, [:reverses_journal_id],
             where: "reverses_journal_id IS NOT NULL"
           )

    # Compares, for each account, everything reversed so far with the original.
    # Locking the original first makes concurrent reversals take turns, so that each
    # one sees those committed before it.
    execute(
      """
      CREATE FUNCTION check_reversal_is_within_original() RETURNS trigger LANGUAGE plpgsql AS $$
      DECLARE
        original_kind text;
      BEGIN
        SELECT kind INTO original_kind
        FROM ledger_journals WHERE id = NEW.reverses_journal_id
        FOR NO KEY UPDATE;

        IF original_kind <> 'award' THEN
          RAISE EXCEPTION 'journal % reverses a journal that is not an award', NEW.id
            USING ERRCODE = 'check_violation', CONSTRAINT = 'reversal_is_within_original';
        END IF;

        IF EXISTS (
          SELECT FROM (
            SELECT
              coalesce(sum(change) FILTER (WHERE journal_id = NEW.reverses_journal_id), 0) AS original,
              coalesce(sum(change) FILTER (WHERE journal_id <> NEW.reverses_journal_id), 0) AS reversed,
              coalesce(sum(change) FILTER (WHERE journal_id = NEW.id), 0) AS current
            FROM (
              SELECT posting.journal_id, posting.account_id,
                CASE posting.direction WHEN 'debit' THEN posting.amount ELSE -posting.amount END AS change
              FROM ledger_postings posting
              JOIN ledger_journals journal ON journal.id = posting.journal_id
              WHERE journal.id = NEW.reverses_journal_id
                OR journal.reverses_journal_id = NEW.reverses_journal_id
            ) changes
            GROUP BY account_id
          ) accounts
          WHERE abs(reversed) > abs(original) OR current * original > 0
        ) THEN
          RAISE EXCEPTION 'journal % reverses more than the original', NEW.id
            USING ERRCODE = 'check_violation', CONSTRAINT = 'reversal_is_within_original';
        END IF;

        RETURN NULL;
      END
      $$
      """,
      "DROP FUNCTION check_reversal_is_within_original()"
    )

    execute(
      """
      CREATE CONSTRAINT TRIGGER reversal_is_within_original
        AFTER INSERT ON ledger_journals
        DEFERRABLE INITIALLY DEFERRED
        FOR EACH ROW WHEN (NEW.reverses_journal_id IS NOT NULL)
        EXECUTE FUNCTION check_reversal_is_within_original()
      """,
      "DROP TRIGGER reversal_is_within_original ON ledger_journals"
    )
  end
end
