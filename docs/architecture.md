# Architecture

PointsBank is a modular monolith. The domain is divided into bounded contexts,
written as Phoenix contexts, and the web layer only delivers them over HTTP.

**Status:** everything described here is implemented.

## Contexts

| Context | Owns | Public functions |
|---|---|---|
| Ledger | Accounts, journals, postings, balances, top-ups | `top_up`, `lock_accounts`, `post`, `movements`, `prepaid_balance`, `points_balance`, `balance_before`, `list_top_ups`, `settled_until`, `close_until`, `check_integrity`, `rebuild_balances`, and functions to open and fetch accounts |
| Partners | Buyers and their price schedules | `register_buyer`, `fetch_buyer`, `list_buyers`, `change_email`, `schedule_price`, `price_in_force` |
| Membership | Members and membership numbers | `enroll_member`, `resolve`, `membership_numbers` |
| Issuance | Awards and reversals | `award_points`, `reverse_award`, `list_awards`, `list_activity`, `remaining_points` |
| Reporting | Statements, reconciliation, notifications | `read_statement`, `finalize_statement`, `notify_statement_ready`, `reconcile`, `latest_reconciliation` |

### Why the boundaries fall here

- **Ledger** knows accounts and postings, not why value moves. It can therefore
  guarantee balance on its own. Top-ups live here because they involve no pricing,
  member or award.
- **Partners** owns price because price is negotiated with a buyer. It answers "which
  price applies?" and "what do this many points cost at it?" and never sees an award.
- **Membership** is separate from Partners because one member receives points from
  many buyers and belongs to none of them.
- **Issuance** holds the rules that combine a buyer, a member, a price and the ledger.
- **Reporting** reads what the others recorded and never changes a balance. It asks Ledger for
  balances and top-ups, Issuance for awards and reversals, and Partners for the address of a
  buyer. The checks of the reconciliation belong to Ledger, because they need its tables;
  Reporting runs them, records the result and raises the alarm.

## Dependencies

```
PointsBankWeb ──> public context modules
Reporting     ──> Issuance, Partners, Ledger
Issuance      ──> Partners, Membership, Ledger
Partners      ──> Ledger
Membership    ──> Ledger
Ledger        ──> no other context
```

`Idempotency` is a small shared module, not a context. Ledger and Issuance use it.

Partners and Membership depend on Ledger because registering a buyer or enrolling a
member opens its account. An unknown buyer therefore has no account, and Ledger can
reject a top-up without knowing about buyers.

`Repo.snapshot/1` runs several queries on one consistent view of the database. Only the
reconciliation needs it.

Contexts exchange IDs and plain structs, never Ecto schemas. There are no foreign
keys between tables of different contexts.

Ledger exports the values that others need to build a journal: `Account`, `Posting`,
`Journal`, `MonetaryAmount` and `PointsQuantity`. Its schemas and queries are private.

The [`boundary`](https://hexdocs.pm/boundary) compiler checks the declared
dependencies. A forbidden call is a warning, and `mix precommit` and the production
image build treat warnings as errors. `PointsBank.Repo` is a boundary of its own, so
the web layer cannot query the database.

## Layers inside a context

| Layer | Contents | May use |
|---|---|---|
| Functional core | Journal balancing, cost and validity of prices, sufficient funds, refund allocation, periods, totals and states of statements | Plain data and `Decimal` |
| Imperative shell | The context module: transactions, locks, side effects | Core, persistence, public functions of allowed contexts |
| Persistence | Private Ecto schemas and queries | `PointsBank.Repo` |

The core receives the time as an argument and never reads a clock. Changesets check
the shape of data; business rules belong in the core. Here they only turn unique and
foreign key violations into errors.

The price in force is selected by a query, not by the core: it is one indexed lookup, and
a second implementation in Elixir would have to be kept in step with it.

## Transactions

The context that owns the use case opens the transaction: Issuance for awards and
reversals, Ledger for top-ups, Reporting for finalizing a statement. `Ledger.post` joins the caller's transaction and is
the only code that writes journals; it raises if there is no transaction. No network call happens inside a transaction.

An operation claims its idempotency key inside its own transaction. The order of locks and
the reasons for it are in [domain-invariants.md](domain-invariants.md#transactions-and-locking).

Issuance reads the points and cost of awards from Ledger instead of storing them. Ledger
does not know what an award is; it reports what a journal moved.

## HTTP errors

Every error has the same body, `{"error": {"code": ..., "message": ...}}`, and some add
`details`. Contexts return `{:error, reason}` or `{:error, {reason, details}}`, and `FallbackController` maps each reason to a status and message.

## External dependencies

The only one is the service that tells a buyer a statement is ready.

| Part | Module in `PointsBank.Reporting` |
|---|---|
| Port | `Notifier`, a behaviour. Its errors say what is known: `temporary`, `outcome_unknown` or `permanent` |
| Message | `StatementReady`, which has no email or SMTP details |
| Adapter | `EmailNotifier`, with Swoosh over SMTP. It turns SMTP replies into those errors |
| Test double | `MockNotifier`, defined with Mox |

`config :points_bank, PointsBank.Reporting.Notifier` selects the adapter. The SMTP server comes
from the environment; in development it is Mailpit.

The SMTP client waits up to 20 minutes for a reply and repeats failures by itself. The adapter
gives it 30 seconds and turns its repeats off, so that Oban alone decides about retries. If the
client crashes, the outcome is unknown, and the job records that like any other failure.

## Background jobs

| Job | Started by | Attempts | Repeated when |
|---|---|---|---|
| `ReconciliationWorker` | Schedule, 02:00 UTC | 5, over about 80 minutes | The check could not be completed |
| `StatementNotificationWorker` | Finalizing a statement | 12, over about 12 hours | The error is `temporary` or `outcome_unknown` |

Finding discrepancies is a result, not a failure, so that job is not repeated. Finished jobs are
deleted after 7 days. Jobs of a node that stopped are started again after an hour.

### What is guaranteed about notifications

- The statement, its pending notification and the job commit together. There is no statement
  without a job and no job without a statement.
- Delivery is **at least once** within the attempts, not exactly once. A buyer can get a second
  email if the mail server accepted the first but its answer was lost, or if the process stopped
  before recording the delivery. SMTP offers no way to rule this out.
- Every attempt has the same `Message-ID`, made from the ID of the statement. Some mail systems
  hide duplicates by it.
- Once a delivery is recorded, running the job again sends nothing.
- "Delivered" means that the mail server accepted the message, not that somebody received it.
- A failed notification never affects the statement. `statement_notifications` keeps the status
  and last error, and the log has an error. The exception is a last attempt that is killed, by its
  time limit or because the node stopped: the job is discarded, but the status stays `pending`.

## Frontend

```
frontend/src/
  app/                  layout, navigation, query client, and the choice of adapters
  features/awards/      awards and reversals
  features/statements/  statements
  shared/               HTTP client, money and time formats, buyer selection, basic components
  test/                 the simulated API
```

Both features have the same layers:

| Layer | Contents | May not import |
|---|---|---|
| `domain` | Types, validation of input, periods, explanations of refusals | Anything outside its directory |
| `application` | The gateway interface, and hooks that use it through TanStack Query | `infrastructure`, the HTTP client |
| `infrastructure` | The gateway over HTTP, and Zod schemas that check and map responses | |
| `ui` | Components | `infrastructure`, the HTTP client |

`npm run lint` checks the last column, and that only `shared/http/httpClient.ts` calls `fetch`.
`app/composition.ts` is the only place that connects gateways to their HTTP adapters.

Choosing a buyer is in `shared` because both features need it and neither owns it.

The interface shows amounts and totals as the API sends them. It only formats them, from the
digits of the whole number of cents, because dividing by 100 is inexact for large amounts.

### Failed requests

`ApiError` says what is known about a failed request:

| Kind | Meaning | Did it take effect? |
|---|---|---|
| `rejected` | A 4xx answer | No |
| `server_error`, `no_response`, `invalid_response` | A 5xx answer, no answer within 15 seconds, or an unreadable one | Unknown |

A request with an unknown outcome is repeated once automatically. A refused one is not.

### Idempotency keys

`shared/operation` gives every award and reversal its key. Until the API accepts or refuses the
operation, submitting the same values sends the same key again, also after moving to the other
page. Different values, or the same values after an answer, are a new operation. Keys are kept in
memory, so reloading the page loses them.

A second click while a request is running does nothing.

### Configuration

`VITE_API_BASE_URL` is optional and set when the frontend is built; the default is `/api/v1` on
the same origin, which is what both Compose stacks use. Everything in a `VITE_` variable is readable in the browser, so none may contain a secret.

## Runtime

nginx serves the compiled frontend and proxies `/api` to Phoenix; Vite does the same
in development. The browser sees one origin, so CORS is not needed.
