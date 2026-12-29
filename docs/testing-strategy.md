# Testing strategy

Tests show behaviour and need no external service. PostgreSQL is part of the system,
so it is used for real and never mocked.

## The scenarios of the brief

The backend tests are in `backend/test/points_bank/`, those of the frontend in `frontend/src/`.

| Scenario | Shown by |
|---|---|
| 1. Concurrent awards | `issuance/concurrency_test.exs`: "two awards that together exceed the balance: exactly one succeeds" |
| 2. Insufficient balance | `issuance_test.exs`: "is rejected when it costs more than the balance, and changes nothing" |
| 3. Concurrent reversals | `issuance/concurrency_test.exs`: "two reversals of one award cannot reverse more than it contains" |
| 4. Idempotency | `issuance_test.exs`: "returns the original, even after a price change and a reversal" and "with other content is a conflict"; for simultaneous requests `issuance/concurrency_test.exs` |
| 5. Over-reversal | `issuance_test.exs`: "of more points than remain is rejected and changes nothing" |
| 6. Rate change mid-period | `../points_bank_web/contract_test.exs`: `statement.json`, with three prices in one period |
| 7. Historical reproducibility | `reporting/statements_test.exs`: "later prices, awards and reversals leave it unchanged"; for a period that is closed but not finalized, `statement.json` |
| 8. An external call times out | `reporting/email_notifier_test.exs`: "silence after the message was handed over leaves the outcome unknown"; for a client of this API, `features/awards/ui/AwardsPage.test.tsx`: "automatic and manual retries of an unanswered award keep its key" |
| 9. Notifier down | `reporting/notification_test.exs`: "retries temporary failures and unknown outcomes with the same identifier" |
| 10. Figures agree | `../points_bank_web/contract_test.exs` and `test/contract/contract.test.tsx`, which share `statement.json` |

## What exists

### Backend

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
| `reporting/statements_test.exs` | Balances, several prices, fractions of cents, reversals across periods, finalizing, reproducibility |
| `reporting/concurrency_test.exs` | Simultaneous finalizations, the cutoff, atomic job creation, and reconciliation during writes |
| `reporting/reconciliation_test.exs` | Every kind of discrepancy, caused on purpose, and that none is repaired |
| `reporting/notification_test.exs` | Delivery, retries, permanent failures and repeated jobs, with a mocked notifier |
| `reporting/email_notifier_test.exs` | The real adapter against a mail server on localhost that refuses, disconnects or goes silent |
| `*_controller*_test.exs` | Status codes and bodies of the API |
| `contract_test.exs` | The responses in `frontend/src/test/contract/` are what the API answers |
| `seeds_test.exs` | The demonstration data is created completely or not at all, is consistent, and gives the statements in the README |
| `error_json_test.exs` | Unhandled errors have the common format |

The commands are in the [README](../README.md#tests-and-checks).

### Frontend

| Test in `frontend/src/` | Shows |
|---|---|
| `features/*/domain/domain.test.ts` | Validation, periods and explanations of refusals |
| `features/awards/infrastructure/httpAwardsGateway.test.ts` | Paths, bodies, keys and mapping to the domain |
| `features/awards/ui/AwardsPage.test.tsx` | Awarding, full and partial reversals, refusals, conflicts, double clicks, and keys after a lost answer |
| `features/statements/ui/StatementsPage.test.tsx` | Figures exactly as received, states, and finalizing |
| `shared/http/httpClient.test.ts` | Errors, timeouts, cancellation and unexpected responses |
| `shared/money/formatMoney.test.ts` | Exact formatting up to 2^53 − 1 |
| `shared/operation/OperationKeys.test.ts` | When a key is repeated and when it is new |
| `app/App.test.tsx` | Choosing a buyer and moving between the pages |
| `test/contract/contract.test.tsx` | The interface understands the real responses of the API and shows their amounts |

The files in `frontend/src/test/contract/` connect both sides. If the backend's test fails after an
intended change, update the file and run the frontend's tests. The other frontend tests write
their own responses, and none uses a real browser.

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

In the backend, only the notifier, at its behaviour, with Mox. The job's reaction to each outcome can then be
tested without mail.

The email adapter is not mocked in its own test. `PointsBank.SmtpServer` is a small mail server
that the test starts on localhost, so the real SMTP client runs into real timeouts and lost
connections. Authentication and TLS are not covered by any test.

In the frontend, only the network. `test/fakeApi.ts` replaces `fetch`, so a test of a page runs the
real components, hooks, mapping and HTTP client. A fake gateway would skip the code that decides
whether an outcome is known.
