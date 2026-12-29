# Testing strategy

Tests show behaviour and need no external service. PostgreSQL is part of the system,
so it is used for real and never mocked.

## What exists

| Test | Shows |
|---|---|
| `health_controller_test.exs` | The API answers and reaches the database |
| `error_json_test.exs` | Unhandled errors are rendered as JSON |
| `oban_test.exs` | The migrated schema accepts durable jobs |
| `App.test.tsx` | The frontend renders, and the test setup works |

The commands are in the [README](../README.md#tests-and-checks).

## What will be added with each feature

| Kind | Covers | How |
|---|---|---|
| Domain | Cost, refund allocation, price selection, journal balancing | ExUnit without a database; StreamData for rounding and allocation |
| Constraints | Unbalanced journals, changed postings, negative balances | Writes that bypass the domain and must be rejected |
| API | Status codes, validation, error responses | `ConnCase` |
| Concurrency | Simultaneous awards, reversals and retries | Separate database connections, see below |
| Jobs | Reconciliation drift, notification retries | `Oban.Testing` and a Mox notifier |
| Frontend | Domain model, mapping, form and error states | Vitest and React Testing Library with a fake API adapter |

## Concurrency tests

`DataCase` and `ConnCase` run each test in one rolled-back transaction. Processes
sharing that connection cannot compete for locks, so a concurrency test written with
them would pass without proving anything. Those tests must use independent connections
and committed data, and clean up afterwards.

## What is mocked

Only the notifier, at its behaviour. Its email adapter gets a separate test. Mox and
StreamData will be installed with the first test that uses them.
