# PointsBank

The points bank of a prepaid loyalty programme. Buyers prepay in EUR and award
points to members; every balance comes from a double-entry ledger.

**Status:** the backend and both frontend features, awards and statements, are complete.

## Setup

You need Docker with Compose 2.24.4 or later. Elixir and Node are not needed on
the host.

```bash
cp .env.example .env
mkdir -p backend/deps backend/_build frontend/node_modules
```

The directories are mount points. Docker would otherwise create them owned by root.

Fill in the two empty values in `.env`: `POSTGRES_PASSWORD` (`openssl rand -hex 16`)
and `SECRET_KEY_BASE` (`openssl rand -base64 48`). `SMTP_HOST` matters only for the
production-oriented stack; its example value lets everything run except email. If `id -u` is not 1000, also set
`HOST_UID` and `HOST_GID`.

### Development

```bash
docker compose -f docker-compose.yml -f docker-override.yml up --build
```

| Service | Address |
|---|---|
| Frontend (hot module replacement) | http://localhost:5174 |
| API (code reloading) | http://localhost:4000/api/health |
| Mailpit | http://localhost:8025 |
| PostgreSQL | localhost:5433 |

The first start compiles all dependencies and takes longer. Dependencies and
migrations are updated on every start. Example buyers and members are created once, and
the buyer IDs are printed by:

```bash
docker compose -f docker-compose.yml -f docker-override.yml logs migrate
```

### Production-oriented

```bash
docker compose -f docker-compose.yml up --build -d
```

The application is at http://localhost:8088, with the API under `/api`. The
`migrate` service applies pending migrations, and the backend starts only if it
succeeds. There is no TLS: it is expected to terminate in front of this stack.

The two stacks have separate project names, containers and databases, so both can
run at once. Stop either one with the same `-f` arguments and `down`. Adding `-v`
also deletes its database. All ports can be changed in `.env`.

## Using the interface

Choose a buyer at the top; it stays selected on both pages. The example buyers start without a
balance, so [top one up](#api) first. The example members are `MEMBER0001` and `MEMBER0002`.

- **Awards:** award points by membership number, see the latest awards and the prepaid balance,
  and reverse some or all points of an award.
- **Statements:** choose the first and last day of a period, both included, to see its
  statement. Once the period has ended, it can be finalized, which notifies the buyer.

If an answer never arrives, the interface says that the outcome is unknown. Submitting the same
values again is then safe, unless the page was reloaded in between: check the list of awards first.

The production-oriented stack starts without buyers.

## Tests and checks

With the development stack running:

```bash
alias dev='docker compose -f docker-compose.yml -f docker-override.yml'

dev exec backend mix precommit      # compile, lockfile, format, tests
dev exec frontend npm test
dev exec frontend npm run lint
dev exec frontend npm run typecheck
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

```bash
API=http://localhost:4000/api/v1/buyers/$BUYER_ID

curl $API/top-ups -H 'content-type: application/json' -H 'idempotency-key: top-up-1' \
  -d '{"amount_cents": 100000}'

curl $API/awards -H 'content-type: application/json' -H 'idempotency-key: award-1' \
  -d '{"membership_number": "MEMBER0001", "points": 200}'

curl $API/awards/$AWARD_ID/reversals -H 'content-type: application/json' \
  -H 'idempotency-key: reversal-1' -d '{"points": 50}'
```

An award, and a reversal of it:

```json
{"data": {"id": "…", "buyer_id": "…", "membership_number": "MEMBER0001", "points": 200,
          "currency": "EUR", "cost_cents": 170, "eur_per_point": "0.0085", "price_id": "…",
          "awarded_at": "2026-12-29T12:00:00.000000Z"}}

{"data": {"id": "…", "award_id": "…", "points": 50, "currency": "EUR", "refund_cents": 42,
          "reversed_at": "2026-12-29T12:05:00.000000Z"}}
```

To reverse an award completely, send its `remaining_points` from the list of awards. The
list accepts `limit` (1 to 100, by default 50) and `cursor`, the `next_cursor` of the
previous page.

### Statements

A period is a number of whole UTC days that includes `from` and excludes `to`, at most 366. This
is January 2026:

```bash
curl "$API/statements?from=2026-01-01&to=2026-02-01"

curl $API/statements -H 'content-type: application/json' \
  -d '{"from": "2026-01-01", "to": "2026-02-01"}'
```

```json
{"data": {"id": "…", "buyer_id": "…", "status": "finalized", "currency": "EUR",
          "period": {"from": "2026-01-01", "to": "2026-02-01"},
          "as_of": "2026-02-01T08:00:00.000000Z",
          "totals": {"opening_balance_cents": 0, "top_ups_cents": 1000, "awards_cents": 170,
                     "reversals_cents": 42, "closing_balance_cents": 872},
          "entries": [{"id": "…", "type": "award", "occurred_at": "…", "amount_cents": 170,
                       "award_id": "…", "membership_number": "MEMBER0001", "points": 200,
                       "eur_per_point": "0.0085"}]}}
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
docker compose -f docker-compose.yml exec backend \
  bin/points_bank rpc 'IO.inspect(PointsBank.Reporting.reconcile())'
docker compose -f docker-compose.yml exec backend \
  bin/points_bank rpc 'IO.inspect(PointsBank.Reporting.latest_reconciliation())'
```

Finalizing a statement sends an email in the background, retried for about 12 hours. In
development it appears in Mailpit. Buyers registered before addresses existed need
`PointsBank.Partners.change_email/2` first. What is guaranteed is in
[docs/architecture.md](docs/architecture.md#what-is-guaranteed-about-notifications).

## Architecture

The backend is a modular monolith with five contexts:

| Context | Responsibility |
|---|---|
| Ledger | Accounts, balanced journals and balances. It does not know why value moves |
| Partners | Buyers and their prices, which are negotiated per buyer |
| Membership | Members, who belong to no buyer |
| Issuance | Awards and reversals, which combine the three above |
| Reporting | Statements, reconciliation and notifications. It never changes a balance |

The compiler checks which context may call which. The reasons for these boundaries, and the
structure of the frontend, are in [docs/architecture.md](docs/architecture.md).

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
- Buyers can split awards so that each costs less than half a cent and is free. Real use needs a
  minimum award.
- A buyer can get the same email twice, because SMTP cannot confirm a delivery whose answer was lost.
- Nobody is authenticated, and the list of buyers is visible to every client.

With more time:

- Keep unanswered idempotency keys across page reloads.
- Page the entries of large statements.
- Run the browser checks automatically; so far they were made by hand.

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
