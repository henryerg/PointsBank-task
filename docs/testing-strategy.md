# Testing strategy

Tests show behaviour and need no external service. PostgreSQL is part of the system,
so it is used for real and never mocked.

## What exists

| Test | Shows |
|---|---|
| `ledger/posting_test.exs`, `ledger/journal_test.exs` | Amounts, directions, units and balancing in each book; property-based |
| `partners/price_test.exs` | Exact half-even cost, compared with integer arithmetic; property-based |
| `partners_test.exs`, `membership_test.exs` | Price in force, scheduling rules, membership numbers |
| `ledger_test.exs` | Top-ups, posting, rollback, and stored balances against postings |
| `idempotency_test.exs` | Keys, fingerprints, replays, conflicts and released keys |
| `issuance/award_test.exs` | Funds, refund allocation and journals, without a database; property-based |
| `issuance_test.exs` | Awards, reversals, replays, rollback and paging; conservation of the total owed, property-based |
| `issuance/concurrency_test.exs` | Overspending, over-reversal, duplicate requests, deadlocks and price changes, with separate connections |
| `ledger/database_constraints_test.exs` | What PostgreSQL rejects when the domain is bypassed |
| `ledger/concurrency_test.exs` | Locking, with separate connections |
| `reporting/statement_test.exs` | Periods, totals, order and states of statements, without a database; property-based |
| `reporting/statements_test.exs` | Balances, several prices, fractions of cents, reversals across periods |
| `reporting/concurrency_test.exs` | The cutoff, and reconciliation during writes |
| `reporting/reconciliation_test.exs` | Every kind of discrepancy, caused on purpose, and that none is repaired |
| `*_controller*_test.exs` | Status codes and bodies of the API |
| `error_json_test.exs` | Unhandled errors have the common format |
| `App.test.tsx` | The frontend renders, and the test setup works |

The commands are in the [README](../README.md#tests-and-checks).

## What will be added with each feature

| Kind | Covers | How |
|---|---|---|
| Jobs | Notification retries | `Oban.Testing` and a Mox notifier |
| Frontend | Domain model, mapping, form and error states | Vitest and React Testing Library with a fake API adapter |

## Tests that need real commits

`DataCase` and `ConnCase` run each test in one rolled-back transaction. Processes
sharing that connection cannot compete for locks, so a concurrency test written with
them would pass without proving anything. Deferred constraints are not checked either,
because the transaction never commits.

`CommittedCase` is for those tests. It runs code on separate connections, commits, and
deletes the data afterwards, for which it disables the append-only triggers in its own
transaction. These tests are not async.

Tests of statements for past periods use `backdate/2` from `PointsBank.Fixtures`, because no
public function accepts a date. `without_triggers/1` is for tests that damage data on purpose.

## What is mocked

Nothing yet. The notifier will be mocked at its behaviour with Mox, and its email adapter
will get a separate test.
