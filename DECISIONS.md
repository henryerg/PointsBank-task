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

**Decision:** when somebody finalizes it with `POST`, after the period has ended. `GET` shows any
period without storing anything or notifying anybody.
**Alternative:** a monthly job that finalizes every buyer's statement.
**Why:** the brief does not say that periods are months. A schedule can be added later by calling
the same function.
**Cost:** nobody is notified until somebody asks for the statement.

### Are finalized statements stored?

**Decision:** yes, as one immutable row that contains its entries.
**Alternative:** calculate them each time, which gives the same figures because the ledger is
immutable.
**Why:** the document a buyer was notified about stays as it was even if the code that builds
statements changes. One row can be protected completely; entries in a table of their own could
be added to later.
**Cost:** a copy of ledger figures, and large statements are large rows.

### Does finalizing a statement need an idempotency key?

**Decision:** no, unlike every other `POST`.
**Alternative:** require one for uniformity.
**Why:** buyer and period already identify the statement, so a key could only add a conflict.

### What if we cannot tell whether an email was sent?

**Decision:** send it again.
**Alternative:** stop and leave it to a person.
**Why:** a second identical email does little harm; a buyer who is never told does not look.
For a payment the answer would be the opposite.

### What does reconciliation do about a discrepancy?

**Decision:** record it and log an error.
**Alternative:** repair stored balances from the postings.
**Why:** a silent repair hides the bug that caused the drift. `Ledger.rebuild_balances/0` exists
for when somebody has decided.

### What does an idempotency key cover?

**Decision:** one buyer, one operation, and only if it succeeded. Failures are not stored.
**Alternative:** store failures too.
**Why:** a buyer rejected for insufficient balance should be able to top up and retry
the same request.

### Is the idempotency key optional?

**Decision:** no. Every `POST` that moves money or points requires one.
**Alternative:** accept requests without a key.
**Why:** without a key, a client that gets no answer cannot find out whether it was charged.
Requiring it later would break clients.

### What does a repeated request return?

**Decision:** the original result, read back from the immutable records. The key stores only
the ID of the record.
**Alternative:** store a copy of the response.
**Why:** a copy would be a second version of financial data. This also means that responses
to `POST` cannot contain anything that changes later, such as an award's remaining points.

### How are fractional cents rounded?

**Decision:** half to even, once per award. Refunds are allocated cumulatively.
**Alternative:** half up, or rounding each refund separately.
**Why:** half up resolves every tie in the programme's favour, which adds up over many
awards. Separate rounding could refund more or less than the award cost.
**Cost:** a buyer checking by hand may expect 0.5 cents to become 1.

### Can an award be free?

**Decision:** yes, if its cost rounds to zero cents.
**Alternatives:** charge at least one cent, set a minimum number of points, or carry
fractions over to the next award.
**Why:** charging a cent would contradict the agreed price, and carrying fractions over
would make the cost of an award depend on others. The brief sets no minimum.
**Cost:** a buyer whose price is below one cent per point can split awards to pay less. This
needs a commercial rule, such as a minimum award, before real use.

### How are buyers, members and prices created?

**Decision:** seeds and context functions.
**Alternative:** administration endpoints.
**Why:** the brief does not ask for them.

### How does an operator choose a buyer?

**Decision:** `GET /api/v1/buyers` returns the ID and name of every buyer.
**Alternative:** type the buyer's ID.
**Why:** nobody knows IDs by heart. It returns no email addresses, because the interface does not
need them.
**Cost:** every client can see all buyers. With authentication, a buyer must see only itself.

### How can demonstration data have a history?

**Decision:** the seeds call the public functions while the clock of the database is simulated.
**Alternatives:** insert rows with past dates, or let the public functions accept a date.
**Why:** inserted rows could break the rules they are meant to demonstrate, and a date parameter
would make backdating possible for everybody.
**Cost:** the seeds depend on how the ledger reads the time. If that changes, their test fails.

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

### Awards do not store points or money

**Decision:** an award refers to its journal, and its amounts are read from there. The price
is stored with the award, because the ledger does not know prices.
**Alternative:** store points and cost with the award as well.
**Why:** there is no second figure that could differ from the ledger.
**Cost:** listing awards needs a query for their journals.

### Reversal journals reference the journal they reverse

**Decision:** a trigger compares all reversals of a journal with the original.
**Alternative:** rely on the lock and the check in Issuance.
**Why:** the check in the database also holds for simultaneous transactions and for code that
forgets the lock. It could not be a simple constraint, because it involves several rows.

### Ledger does not reference buyers or members

**Decision:** `ledger_accounts.owner_id` has no foreign key.
**Alternative:** reference both tables.
**Why:** those tables belong to other contexts. Registration creates the owner and its
account in one transaction, so neither exists alone.

### Separate development and production stacks

**Decision:** `compose.override.yml` changes the Compose project name.
**Alternative:** share one project.
**Why:** both can run at once, and development cannot touch the other database.

### Development is the default of Compose

**Decision:** the standard names `compose.yml` and `compose.override.yml`, so that
`docker compose watch` needs no arguments. A production machine sets `COMPOSE_FILE=compose.yml`.
**Alternative:** a custom name for the overrides, which needs both files named in every command.
The project started that way.
**Why:** development commands are typed most often.
**Cost:** a production machine without that setting would start the development stack.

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

**Decision:** a library is installed in the commit that first uses it: Mox and Swoosh with the
notifications, TanStack Query and Zod with the frontend features.
**Alternative:** install the whole planned stack at the start.
**Why:** each addition can be judged together with the code that needs it.

### No form library or router

**Decision:** plain React state for forms, and the address fragment for the two pages.
**Alternative:** React Hook Form, which the plan allowed where appropriate, and a router.
**Why:** the largest form has two fields. A library would add more than it removes.

### The interface does not predict the cost of an award

**Decision:** the cost is shown after the award.
**Alternative:** calculate it in the browser, or add an endpoint for quotes.
**Why:** a second calculation could differ from the ledger, and the brief asks for no quotes.
**Cost:** an operator learns the price only by awarding.

### Unanswered operations keep their key in memory

**Decision:** the key is remembered per content until the API answers.
**Alternatives:** a new key per click, or keys in the browser's storage.
**Why:** a new key per click could award twice after a timeout. Stored keys would survive a reload,
but need rules for when an old one expires.
**Cost:** after a reload, the operator has to look at the list of awards before trying again.

### The tests of the backend and the frontend share example responses

**Decision:** the backend's tests compare its real responses with JSON files, and the frontend's
tests render the same files.
**Alternatives:** browser tests against the whole stack, or types generated from a specification.
**Why:** the figures of a statement can be followed from the ledger to the screen without starting
both sides together. A specification describes formats, not amounts.
**Cost:** a change of the API means updating the files by hand, and only the responses in them are
covered.

## Changes of direction

### Statements: from a monthly job to finalizing on request

The design in `9cb5830` had a monthly job that generated and announced statements. That assumed
monthly periods, which the brief does not mention, and gave no way to finalize another one.
Finalizing is now an operation of its own. This changed in `b96819d`.

### Statement cutoff: from a shared lock to a closed account

The same design had a statement hold a shared lock on the buyer's balance while reading. That
blocks awards for as long as a statement is being read, and protects a closed period only as long
as the clock is never set back. Reading now takes the lock only to find a safe cutoff, and
finalizing closes the account until the end of the period. Reading changed in `eee0c0f` and
closing in `b96819d`.

### Posting: from one step to lock, decide, post

`Ledger.post/1`, committed in `0bcb435`, locked the accounts and read the time itself. An
award needs that time earlier, to choose its price, and needs the balance to check funds.
Reading them separately would have allowed the price and the journal to have different
times. Locking is now a step of its own that returns both, and posting requires its result.
This changed in `167cf91`.

### Price changes: from an accepted race to a lock

In `0bcb435` a price could commit just after an award made at the same moment with the
previous one, which was documented as acceptable. Scheduling a price now takes the buyer's
lock, so an award's price can always be verified from its timestamp. This changed in
`167cf91`.

### Reversed points: from a counter on the award to the ledger

The design in `9cb5830` had a check on the award for its reversed points, which needs a
counter that changes. Awards are now immutable, and a trigger on the journals enforces the
limit. This changed in `167cf91`.

### Rounding: from half up to half even

The design in commit `9cb5830` chose half up. It was replaced before any calculation was
written, in `0bcb435`, because half up favours one side in every tie.

### Price unit: from cents to EUR

The same design stored `price_per_point_cents`. Prices are agreed in EUR, so storing
`eur_per_point` avoids a conversion whenever a price is entered or shown. This changed in
`0bcb435`.
