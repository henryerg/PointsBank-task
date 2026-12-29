# Architecture

PointsBank is a modular monolith. The domain is divided into bounded contexts,
written as Phoenix contexts, and the web layer only delivers them over HTTP.

**Status:** all contexts are implemented, except that statements cannot be finalized yet. The frontend features are designed here.

## Contexts

| Context | Owns | Public functions |
|---|---|---|
| Ledger | Accounts, journals, postings, balances, top-ups | `top_up`, `lock_accounts`, `post`, `movements`, `prepaid_balance`, `points_balance`, `balance_before`, `list_top_ups`, `settled_until`, `check_integrity`, `list_balance_discrepancies`, `rebuild_balances`, and functions to open and fetch accounts |
| Partners | Buyers and their price schedules | `register_buyer`, `fetch_buyer`, `change_email`, `schedule_price`, `price_in_force` |
| Membership | Members and membership numbers | `enroll_member`, `resolve`, `membership_numbers` |
| Issuance | Awards and reversals | `award_points`, `reverse_award`, `list_awards`, `list_activity` |
| Reporting | Statements, reconciliation, notifications | `read_statement`, `reconcile`, `latest_reconciliation` |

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
  balances and top-ups, and Issuance for awards and reversals. The checks of the reconciliation belong to Ledger, because they need its tables;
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
reversals, Ledger for top-ups. `Ledger.post` joins the caller's transaction and is
the only code that writes journals; it raises if there is no transaction. No network call happens inside a transaction.

An operation claims its idempotency key inside its own transaction. The order of locks and
the reasons for it are in [domain-invariants.md](domain-invariants.md#transactions-and-locking).

Issuance reads the points and cost of awards from Ledger instead of storing them. Ledger
does not know what an award is; it reports what a journal moved.

## HTTP errors

Every error has the same body, `{"error": {"code": ..., "message": ...}}`, and some add
`details`. Contexts return `{:error, reason}` or `{:error, {reason, details}}`, and `FallbackController` maps each reason to a status and message.

## External dependencies

The only one is the notifier that tells a buyer a statement is ready. It will be a
behaviour in Reporting with an email adapter (Mailpit in development) and a Mox
double. An Oban job calls it, so an unavailable notifier delays the email and does
not affect the statement.

## Background jobs

| Job | Started by | Attempts | Repeated when |
|---|---|---|---|
| `ReconciliationWorker` | Schedule, 02:00 UTC | 5, over about 80 minutes | The check could not be completed |

Finding discrepancies is a result, not a failure, so that job is not repeated. Finished jobs are
deleted after 7 days. Jobs of a node that stopped are started again after an hour.

## Frontend

The two features, `awards` and `statements`, will each have a directory under
`frontend/src/features/` with a domain model free of React and HTTP, an API adapter
that maps responses to that model, and the components. `frontend/src/app/` holds the
shell. The frontend displays amounts from the API and never recalculates them.

## Runtime

nginx serves the compiled frontend and proxies `/api` to Phoenix; Vite does the same
in development. The browser sees one origin, so CORS is not needed.
