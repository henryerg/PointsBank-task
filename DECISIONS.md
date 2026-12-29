# Decisions

Decisions made so far, with their alternatives. The design they lead to is in
[docs/](docs/).

## Questions the brief leaves open

### How do buyers top up?

**Decision:** an internal operation.
**Alternative:** card payments through a mocked provider.
**Why:** a provider adds a second external system and pending payment states, which the
brief makes optional. The notifier already raises the problem of a timeout with an
unknown outcome.

### If balances are derived, what can reconciliation find?

**Decision:** store a balance per buyer and member, updated in the same transaction as
the postings, and compare it with the postings every night.
**Alternative:** always sum the postings.
**Why:** summing cannot drift, but it gives the database no way to reject a negative
balance and leaves reconciliation nothing to compare.
**Cost:** a second representation that has to be kept correct. The postings remain the
source of truth, and statements read only them.

### Which period does a reversal belong to?

**Decision:** the one in which it happens.
**Alternative:** the period of the original award.
**Why:** changing the earlier period would break the requirement that closed statements
reproduce exactly.

### Where does a period begin and end?

**Decision:** UTC, including the start and excluding the end.
**Alternative:** a time zone per buyer.
**Why:** the brief mentions no time zones, and this leaves no gap or overlap between
consecutive periods.

### When is a statement ready?

**Decision:** a monthly job generates each buyer's statement and notifies them. Reading
a statement for any other period is possible and does not notify.
**Alternative:** notify on every request.
**Why:** someone reading a statement does not need an email saying that it exists.

### What does an idempotency key cover?

**Decision:** one buyer's successful operation. Failures are not stored.
**Alternative:** store failures too.
**Why:** a buyer rejected for insufficient balance should be able to top up and retry
the same request.

### How are fractional cents rounded?

**Decision:** half to even, once per award. Refunds will be allocated cumulatively.
**Alternative:** half up, or rounding each refund separately.
**Why:** half up resolves every tie in the programme's favour, which adds up over many
awards. Separate rounding could refund more or less than the award cost.
**Cost:** a buyer checking by hand may expect 0.5 cents to become 1.

### How are buyers, members and prices created?

**Decision:** seeds and context functions.
**Alternative:** administration endpoints.
**Why:** the brief does not ask for them.

### Can a price be changed or backdated?

**Decision:** no. Prices are append-only, one per buyer and moment, and start now or later.
**Alternative:** allow corrections for past periods.
**Why:** awards keep the price they were made at, so a backdated price would contradict
them without changing them. The cost is that a mistake can only be fixed from now on.

### How large can an amount be?

**Decision:** 2^53 − 1, for cents, points and balances.
**Alternative:** the full `bigint` range, with amounts sent as strings.
**Why:** JavaScript handles this range exactly, so the API can use JSON numbers. It is
about 90 trillion EUR.

## Technical decisions

### Boundaries are checked by the compiler

**Decision:** the `boundary` library.
**Alternative:** convention and review.
**Why:** a rule that fails the build can be trusted by a newcomer or an AI agent.
**Cost:** one compile-time dependency outside the original stack.

### The database also protects the ledger

**Decision:** triggers check that journals balance at commit, make them immutable, and
reject postings added to a committed journal.
**Alternative:** rely on the domain alone, or revoke privileges from the application's
database user.
**Why:** a statement can be trusted only if no other code path can change its figures.
Privileges would need a second database user and cannot express balancing.
**Cost:** SQL that has to be tested separately, in `database_constraints_test.exs`.

### Ledger does not reference buyers or members

**Decision:** `ledger_accounts.owner_id` has no foreign key.
**Alternative:** reference both tables.
**Why:** those tables belong to other contexts. Registration creates the owner and its
account in one transaction, so neither exists alone.

### Separate development and production stacks

**Decision:** `docker-override.yml` changes the Compose project name.
**Alternative:** share one project.
**Why:** both can run at once, and development cannot touch the other database.

### Migrations run in a one-shot service

**Decision:** a `migrate` service that must succeed before the backend starts.
**Alternative:** migrate when the application boots.
**Why:** a failed migration is visible on its own and does not cause a restart loop.

### `oxlint` instead of ESLint

**Decision:** keep the linter from the current Vite template, with TypeScript 7.1.
**Alternative:** ESLint with TypeScript 6.0. This was the initial plan, because
`typescript-eslint` does not support TypeScript 7 yet.
**Why:** the template no longer uses ESLint, so the reason for the older compiler was gone.

### Dependencies arrive with their first use

**Decision:** Mox, Swoosh, TanStack Query, React Hook Form and Zod are not
installed yet.
**Alternative:** install the whole stack now.
**Why:** each addition will appear in the commit that needs it.

## Changes of direction

### Rounding: from half up to half even

The design in commit `9cb5830` chose half up. It was replaced before any calculation was
written, in the commit that adds pricing, because half up favours one side in every tie.

### Price unit: from cents to EUR

The same design stored `price_per_point_cents`. Prices are agreed in EUR, so storing
`eur_per_point` avoids a conversion whenever a price is entered or shown. This changed in
the same commit.
