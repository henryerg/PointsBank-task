defmodule PointsBank.Repo.Migrations.CloseAccountPeriods do
  use Ecto.Migration

  def change do
    alter table(:ledger_account_balances) do
      # Journals before this moment have been reported, so no more may be added.
      add :closed_until, :utc_datetime_usec
    end

    # The share lock makes a posting that skipped the usual lock wait for a period that
    # is being closed.
    execute(
      """
      CREATE FUNCTION check_posting_is_after_closed_period() RETURNS trigger LANGUAGE plpgsql AS $$
      DECLARE
        account_closed_until timestamp;
      BEGIN
        SELECT closed_until INTO account_closed_until
        FROM ledger_account_balances WHERE account_id = NEW.account_id
        FOR SHARE;

        IF EXISTS (
          SELECT FROM ledger_journals
          WHERE id = NEW.journal_id AND occurred_at < account_closed_until
        ) THEN
          RAISE EXCEPTION 'account % is closed until %', NEW.account_id, account_closed_until
            USING ERRCODE = 'restrict_violation';
        END IF;

        RETURN NEW;
      END
      $$
      """,
      "DROP FUNCTION check_posting_is_after_closed_period()"
    )

    execute(
      """
      CREATE TRIGGER posting_is_after_closed_period
        BEFORE INSERT ON ledger_postings
        FOR EACH ROW EXECUTE FUNCTION check_posting_is_after_closed_period()
      """,
      "DROP TRIGGER posting_is_after_closed_period ON ledger_postings"
    )
  end
end
