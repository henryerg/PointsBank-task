# PointsBank

The points bank of a prepaid loyalty programme. Buyers prepay in EUR and award
points to members; every balance comes from a double-entry ledger.

**Status:** buyers, prices, members, the ledger, top-ups and balances work. Awards,
reversals, statements, background jobs and the frontend features are designed but not
implemented.

## Setup

You need Docker with Compose 2.24.4 or later. Elixir and Node are not needed on
the host.

```bash
cp .env.example .env
mkdir -p backend/deps backend/_build frontend/node_modules
```

The directories are mount points. Docker would otherwise create them owned by root.

Fill in the two empty values in `.env`: `POSTGRES_PASSWORD` (`openssl rand -hex 16`)
and `SECRET_KEY_BASE` (`openssl rand -base64 48`). If `id -u` is not 1000, also set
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
| `POST /api/v1/buyers/:buyer_id/top-ups` | Record funds already received from a buyer |
| `GET /api/v1/buyers/:buyer_id/balance` | A buyer's prepaid balance |
| `GET /api/v1/members/:membership_number/balance` | A member's points balance |
| `GET /api/health` | `200` if the database answers, otherwise `503` |

Amounts are whole cents and whole points, as JSON numbers.

```bash
curl http://localhost:4000/api/v1/buyers/$BUYER_ID/top-ups \
  -H 'content-type: application/json' -d '{"amount_cents": 100000}'
```

```json
{"data": {"id": "…", "buyer_id": "…", "currency": "EUR", "amount_cents": 100000,
          "balance_cents": 100000, "occurred_at": "2026-12-28T12:00:00.000000Z"}}
```

**A top-up is not idempotent yet.** Sending the request twice records it twice.

Errors have a stable `code` and a readable `message`:

```json
{"error": {"code": "buyer_not_found", "message": "No buyer has this ID."}}
```

| Status | Codes |
|---|---|
| 400 | `bad_request`: the body is not valid JSON |
| 404 | `buyer_not_found`, `member_not_found`, `not_found` for an unknown path |
| 422 | `invalid_amount`, `balance_limit_exceeded` |

Buyers, prices and members have no endpoints. They are created with
`PointsBank.Partners` and `PointsBank.Membership`, as in `backend/priv/repo/seeds.exs`.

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
