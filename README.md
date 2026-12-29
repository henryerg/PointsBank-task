# PointsBank

The points bank of a prepaid loyalty programme, built as a technical assessment. Partner
businesses (*buyers*) prepay in EUR and award points to *members*. Each buyer has its own price per
point, which changes over time. Awards can be reversed in full or in part, and the statement of a
past period always shows the same figures. Every balance comes from a double-entry ledger.

| Part | Built with |
|---|---|
| Backend | Elixir 1.20, Phoenix 1.8 (API only), Ecto, PostgreSQL 18, Oban, Swoosh for email |
| Frontend | React 19, TypeScript (strict), Vite, TanStack Query, Zod, Tailwind CSS |
| Tests | ExUnit, StreamData, Mox, Vitest, React Testing Library |
| Runtime | Docker Compose, nginx, Mailpit in development |

**Contents:** [Setup](#setup) · [Demonstration data](#demonstration-data) ·
[Interface](#using-the-interface) · [Tests](#tests-and-checks) · [API](#api) ·
[Background jobs](#background-jobs) · [Architecture](#architecture) ·
[Money and transactions](#money-and-transactions) · [Mocking](#what-is-mocked) ·
[Trade-offs](#trade-offs) · [Limitations](#known-limitations) · [Repository](#repository)

## Setup

You need Docker with Compose 2.32 or later. Elixir and Node are not needed on
the host.

```bash
cp .env.example .env
mkdir -p backend/deps backend/_build frontend/node_modules
```

The directories are mount points. Docker would otherwise create them owned by root.

Then fill in the two empty values in `.env`: `POSTGRES_PASSWORD` (`openssl rand -hex 16`) and
`SECRET_KEY_BASE` (`openssl rand -base64 48`). These commands do it with GNU `sed`:

```bash
sed -i "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=$(openssl rand -hex 16)|" .env
sed -i "s|^SECRET_KEY_BASE=.*|SECRET_KEY_BASE=$(openssl rand -base64 48)|" .env
```

| Variable | Meaning |
|---|---|
| `POSTGRES_USER`, `POSTGRES_PASSWORD`, `POSTGRES_DB` | Database access. The password applies only when the database is first created |
| `SECRET_KEY_BASE` | Phoenix's secret. Both stacks refuse to start without it, but development does not use it |
| `SMTP_HOST`, `SMTP_PORT`, `MAIL_FROM` | The mail server and sender. Development always sends to Mailpit |
| `SMTP_USERNAME`, `SMTP_PASSWORD` | Optional. Setting a username turns on authentication and requires TLS |
| `PHX_HOST`, `POOL_SIZE` | Optional. Public host name and number of database connections |
| `COMPOSE_FILE` | Set it to `compose.yml` on a machine that runs production. Leave it out for development |
| `*_PORT` | Published ports |
| `HOST_UID`, `HOST_GID` | The user that owns files the backend writes in development. Set them if `id -u` is not 1000 |

With the example `SMTP_HOST`, everything works except the delivery of emails.

### Development

```bash
docker compose watch
```

Compose adds `compose.override.yml` to `compose.yml` by itself. Changes of source code are reloaded
in place; changes of dependencies, configuration or a Dockerfile restart or rebuild the service. To
see the logs, run `docker compose logs -f` in another terminal. Ctrl+C stops only the watching;
`docker compose down` stops the stack.

| Service | Address |
|---|---|
| Frontend (hot module replacement) | http://localhost:5174 |
| API (code reloading) | http://localhost:4000/api/health |
| Mailpit | http://localhost:8025 |
| PostgreSQL | localhost:5433 |

The first start compiles all dependencies and takes longer. Every start updates the dependencies,
applies pending migrations and, in an empty database, creates the demonstration data.

### Production-oriented

Add this line to `.env`, so that Compose leaves out the development overrides:

```bash
COMPOSE_FILE=compose.yml
```

```bash
docker compose up --build -d
```

**Without that line, `docker compose up` starts the development stack.** To run production on a
development machine, leave `.env` as it is and name the file:
`docker compose -f compose.yml up --build -d`. The commands below do so, which works in both cases.

The application is at http://localhost:8088, with the API under `/api`. The
`migrate` service applies pending migrations, and the backend starts only if it
succeeds. There is no TLS: it is expected to terminate in front of this stack.

It starts with an empty database. The demonstration data is optional there:

```bash
docker compose -f compose.yml run --rm migrate \
  bin/points_bank eval 'PointsBank.Release.seed()'
```

The two stacks have separate project names, containers and databases, so both can
run at once. `docker compose -f compose.yml down` stops the production-oriented one.

## Demonstration data

`backend/priv/repo/seeds.exs` creates two buyers and the members `MEMBER0001` to `MEMBER0004`. It
calls the same functions as the API, on a simulated clock, so it follows every rule of the ledger.

| Buyer | Price per point |
|---|---|
| Alpine Hotels | 0.0085 EUR, from 15 October 0.0095, in November 0.006, from December 0.0095 |
| City Retail | 0.012345 EUR, from 10 November 0.01 |

These statements show what matters. All dates are in 2026.

| Statement | Opening | Top-ups | Awards | Reversals | Closing |
|---|---|---|---|---|---|
| Alpine Hotels, October | €0.00 | €1,000.00 | €18.02 | €2.83 | €984.81 |
| Alpine Hotels, November | €984.81 | €250.00 | €6.01 | €12.34 | €1,241.14 |
| City Retail, October | €0.00 | €500.00 | €12.36 | €0.00 | €487.64 |
| City Retail, November | €487.64 | €0.00 | €55.86 | €15.43 | €447.21 |

- In October, Alpine Hotels awards 1,001 points twice, for €8.51 and then for €9.51.
- In November, it reverses points of those October awards. The refunds use the October prices,
  although the current price is lower, and October's statement does not change.

The data is created only if there are no buyers. To start again, delete **everything** in the
development database and start the stack anew:

```bash
docker compose down -v
```

## Using the interface

Choose a buyer at the top; it stays selected on both pages.

- **Awards:** award points by membership number, see the latest awards and the prepaid balance,
  and reverse some or all points of an award.
- **Statements:** choose the first and last day of a period, both included, to see its
  statement. Once the period has ended, it can be finalized, which notifies the buyer.

If an answer never arrives, the interface says that the outcome is unknown. Submitting the same
values again is then safe, unless the page was reloaded in between: check the list of awards first.

## Tests and checks

With the development stack running:

```bash
docker compose exec backend mix precommit   # compile, lockfile, format, tests
docker compose exec frontend npm test
docker compose exec frontend npm run lint
docker compose exec frontend npm run typecheck
```

## API

| Method and path | Purpose |
|---|---|
| `GET /api/v1/buyers` | The ID and name of every buyer |
| `POST /api/v1/buyers/:buyer_id/top-ups` | Record funds already received from a buyer |
| `GET /api/v1/buyers/:buyer_id/balance` | A buyer's prepaid balance |
| `POST /api/v1/buyers/:buyer_id/awards` | Award points to a member |
| `GET /api/v1/buyers/:buyer_id/awards` | A buyer's awards with their reversals, newest first |
| `POST /api/v1/buyers/:buyer_id/awards/:award_id/reversals` | Reverse some or all points of an award |
| `GET /api/v1/buyers/:buyer_id/statements?from=&to=` | A buyer's statement for a period |
| `POST /api/v1/buyers/:buyer_id/statements` | Finalize the statement of a closed period and notify the buyer |
| `GET /api/v1/members/:membership_number/balance` | A member's points balance |
| `GET /api/health` | `200` if the database answers, otherwise `503` |

Amounts are whole cents and whole points, as JSON numbers. Prices are strings, because they
have up to 8 decimal places.

These examples work in the development stack with the demonstration data. The first buyer is
Alpine Hotels, and `$AWARD_ID` is its newest award:

```bash
curl http://localhost:4000/api/v1/buyers
BUYER_ID=$(curl -s http://localhost:4000/api/v1/buyers | grep -oE '[0-9a-f-]{36}' | head -1)
API=http://localhost:4000/api/v1/buyers/$BUYER_ID

curl $API/balance
curl http://localhost:4000/api/v1/members/MEMBER0001/balance

curl $API/top-ups -H 'content-type: application/json' -H 'idempotency-key: top-up-1' \
  -d '{"amount_cents": 100000}'

curl $API/awards -H 'content-type: application/json' -H 'idempotency-key: award-1' \
  -d '{"membership_number": "MEMBER0001", "points": 200}'

AWARD_ID=$(curl -s "$API/awards?limit=1" | grep -o '"id":"[^"]*' | head -1 | cut -d'"' -f4)
curl $API/awards/$AWARD_ID/reversals -H 'content-type: application/json' \
  -H 'idempotency-key: reversal-1' -d '{"points": 50}'
```

An award, and a reversal of it:

```json
{"data": {"id": "…", "buyer_id": "…", "membership_number": "MEMBER0001", "points": 200,
          "currency": "EUR", "cost_cents": 190, "eur_per_point": "0.0095", "price_id": "…",
          "awarded_at": "2026-12-29T12:00:00.000000Z"}}

{"data": {"id": "…", "award_id": "…", "points": 50, "currency": "EUR", "refund_cents": 48,
          "reversed_at": "2026-12-29T12:05:00.000000Z"}}
```

To reverse an award completely, send its `remaining_points` from the list of awards. The
list accepts `limit` (1 to 100, by default 50) and `cursor`, the `next_cursor` of the
previous page.

### Statements

A period is a number of whole UTC days that includes `from` and excludes `to`, at most 366. This
is October 2026:

```bash
curl "$API/statements?from=2026-10-01&to=2026-11-01"

curl $API/statements -H 'content-type: application/json' \
  -d '{"from": "2026-10-01", "to": "2026-11-01"}'
```

```json
{"data": {"id": "…", "buyer_id": "…", "status": "finalized", "currency": "EUR",
          "period": {"from": "2026-10-01", "to": "2026-11-01"},
          "as_of": "2026-12-29T12:00:00.000000Z",
          "totals": {"opening_balance_cents": 0, "top_ups_cents": 100000, "awards_cents": 1802,
                     "reversals_cents": 283, "closing_balance_cents": 98481},
          "entries": [{"id": "…", "type": "award", "occurred_at": "2026-10-05T14:30:00.000000Z",
                       "amount_cents": 851, "award_id": "…", "membership_number": "MEMBER0001",
                       "points": 1001, "eur_per_point": "0.0085"}, …]}}
```

`type` is `top_up`, `award` or `reversal`, and says whether the amount was added or subtracted.
Top-ups have no award, member, points or price; those fields are `null`.

`status` is `open` until the period ends, then `closed`, and `finalized` after the `POST`. `GET`
never stores anything; without a finalized statement its `id` is `null`. The `POST` answers `201`
the first time and `200` with the same statement afterwards, so it needs no `Idempotency-Key`.

### Repeating a request

Every `POST` that moves money or points requires an `Idempotency-Key` header with 1 to 255 visible ASCII characters.
After a timeout, send the same request with the same key: it takes effect once, and the
response is the original one. A key can be reused after an error, but not for a different
request that follows a successful one.

### Errors

Errors have a stable `code` and a readable `message`. Some have `details`:

```json
{"error": {"code": "insufficient_balance",
           "message": "The prepaid balance does not cover the cost of the award.",
           "details": {"required_cents": 170, "available_cents": 100}}}
```

| Status | Codes |
|---|---|
| 400 | `idempotency_key_required`, `invalid_idempotency_key`, `bad_request` if the body is not valid JSON |
| 404 | `buyer_not_found`, `member_not_found`, `award_not_found`, `not_found` for an unknown path |
| 409 | `idempotency_conflict` |
| 422 | `invalid_amount`, `invalid_points`, `invalid_membership_number`, `invalid_page`, `invalid_period`, `period_not_closed`, `no_price_in_force`, `insufficient_balance`, `reversal_exceeds_remaining`, `cost_out_of_range`, `balance_limit_exceeded` |
| 500 | `statement_inconsistent` if the entries do not explain the balance; it is logged |

There are no endpoints to create buyers, prices or members. They are created with
`PointsBank.Partners` and `PointsBank.Membership`, as in `backend/priv/repo/seeds.exs`.

## Background jobs

The ledger is reconciled every night at 02:00 UTC. To do it now, or to see the last result:

```bash
docker compose -f compose.yml exec backend \
  bin/points_bank rpc 'IO.inspect(PointsBank.Reporting.reconcile())'
docker compose -f compose.yml exec backend \
  bin/points_bank rpc 'IO.inspect(PointsBank.Reporting.latest_reconciliation())'
```

Finalizing a statement sends an email in the background, retried for about 12 hours. In
development it appears in Mailpit. Buyers registered before addresses existed need
`PointsBank.Partners.change_email/2` first. What is guaranteed is in
[docs/architecture.md](docs/architecture.md#what-is-guaranteed-about-notifications).

## Architecture

The backend is a modular monolith. Each of its five contexts owns its tables, and the others can
use only its public functions:

| Context | Responsibility | Why it is separate |
|---|---|---|
| Ledger | Accounts, balanced journals, balances, top-ups | It does not know why value moves, so it can guarantee balance on its own |
| Partners | Buyers and their prices | A price is negotiated with a buyer and exists without any award |
| Membership | Members | A member receives points from many buyers and belongs to none |
| Issuance | Awards and reversals | Only these rules need a buyer, a member, a price and the ledger together |
| Reporting | Statements, reconciliation, notifications | It reads what the others recorded and never changes a balance |

```
Web ──> Reporting ──> Issuance ──> Partners, Membership ──> Ledger
```

The arrows are simplified: Reporting and Issuance also call Ledger directly, and the web layer calls
every context. The compiler checks which context may call which. Calculations are pure functions; the contexts
around them handle transactions; the web layer only translates HTTP. The frontend has the same
separation inside each feature. Details are in [docs/architecture.md](docs/architecture.md).

## Money and transactions

- Money is whole cents and points are whole numbers. Prices are exact decimals. There are no floats.
- An award costs `points × price`, rounded once, half to even. It keeps its price forever.
- Refunds are allocated cumulatively, so partial reversals of a whole award add up to its exact cost.
- Each journal balances separately in EUR and in points. An award moves what is owed from the buyer
  to the member, so the total owed changes only with a top-up.
- A top-up, award or reversal is one transaction. It locks the buyer's balance, so operations of one
  buyer take turns, and commits its idempotency key together with its result.
- PostgreSQL enforces the main rules again: balanced and immutable journals, no negative balances and
  no reversal beyond the award.

The rules, the order of locks and what enforces each rule are in
[docs/domain-invariants.md](docs/domain-invariants.md).

## What is mocked

- **The notifier**, at its Elixir behaviour, because it is the only external service. Its real
  adapter is tested against a small mail server on localhost.
- **The network**, in frontend tests. Everything from the components to the HTTP client is real.

PostgreSQL is never mocked, because locks and constraints are part of what is tested. Details are
in [docs/testing-strategy.md](docs/testing-strategy.md).

## Trade-offs

The reasons are in [DECISIONS.md](DECISIONS.md). The ones that matter most:

- Balances are stored as well as derived. That lets the database reject overdrafts, and costs a
  nightly comparison with the postings.
- Buyers can split awards so that each costs at most half a cent and is free. Real use needs a
  minimum award.
- A buyer can get the same email twice, because SMTP cannot confirm a delivery whose answer was lost.

## Known limitations

- Nobody is authenticated, and the list of buyers is visible to every client. The brief excludes this.
- Reloading the page loses the idempotency key of an operation that was not answered.
- A statement is returned in one piece, however many entries it has.
- Dates rely on the clock of the database not being set back before a period is finalized.
- A notification stays `pending` if its last attempt is killed instead of failing.
- No test uses a browser, and none covers SMTP authentication or TLS.

With more time I would keep unanswered keys across reloads, page the entries of statements, run
browser tests against the whole stack, and add a minimum award.

## Repository

| Path | Contents |
|---|---|
| `backend/` | Phoenix API and the domain |
| `frontend/` | React application |
| [docs/architecture.md](docs/architecture.md) | Contexts, dependencies and where code belongs |
| [docs/domain-invariants.md](docs/domain-invariants.md) | Financial model, rounding, locking and constraints |
| [docs/testing-strategy.md](docs/testing-strategy.md) | What is tested, how, and what is mocked |
| [DECISIONS.md](DECISIONS.md) | Assumptions, alternatives and trade-offs |
| [CLAUDE.md](CLAUDE.md) | Instructions for AI coding tools |
