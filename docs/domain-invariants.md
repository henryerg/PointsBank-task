# Domain invariants

The financial model and the rules that hold across contexts.

**Status:** this is the approved design. No financial table or calculation exists yet.

## Language

| Term | Meaning |
|---|---|
| Buyer | Partner business that prepays EUR and awards points |
| Member | Person holding points, identified by a membership number |
| Top-up | Increase of a buyer's prepaid balance |
| Award | Points given to a member and paid from the buyer's prepaid balance |
| Reversal | Full or partial undoing of one award |
| Price in force | The buyer's price per point at a given moment |
| Journal | One immutable, balanced financial event |
| Posting | One debit or credit within a journal |
| Statement | A buyer's entries and totals for a period |

## Accounts

EUR and points are separate books. Each journal balances in each book on its own.

| Book | Account | Normal side |
|---|---|---|
| EUR | `programme_funds`: what buyers have paid in (asset) | Debit |
| EUR | `buyer_prepaid`, one per buyer (liability) | Credit |
| EUR | `member_obligation`: value owed to members (liability) | Credit |
| Points | `points_issued` (contra account) | Debit |
| Points | `member_points`, one per member | Credit |

## Postings

`C` is the award's cost in cents and `P` its points. `r` is a refund in cents and `p`
the points reversed.

| Event | EUR book | Points book |
|---|---|---|
| Top-up of `A` | Dr `programme_funds` A, Cr `buyer_prepaid` A | none |
| Award | Dr `buyer_prepaid` C, Cr `member_obligation` C | Dr `points_issued` P, Cr `member_points` P |
| Full reversal | Dr `member_obligation` C, Cr `buyer_prepaid` C | Dr `member_points` P, Cr `points_issued` P |
| Partial reversal | Dr `member_obligation` r, Cr `buyer_prepaid` r | Dr `member_points` p, Cr `points_issued` p |

## Invariants

1. `programme_funds = Σ buyer_prepaid + member_obligation`. Awards and reversals move
   value between the two liabilities, so only a top-up changes the total.
2. `points_issued = Σ member_points`.
3. Prepaid balances and points balances are never negative.
4. Journals and postings are never changed or deleted. A correction is a new journal.
5. The points reversed from an award never exceed the points awarded.
6. Reversing an award completely refunds exactly its original cost.
7. An award keeps its price. Later price changes do not affect it or its reversals.
8. A statement for a closed period always produces the same figures.

## Precision and rounding

- EUR postings are integer cents and points are integers, both `bigint`.
- Prices are `price_per_point_cents`, `numeric(18,6)`. Floats are never used.
- `cost = round_half_up(points × price)`, rounded once per award.
- `refund = round_half_up(C × cumulative points reversed / P) − already refunded`.

Rounding the cumulative refund prevents differences from adding up. For an award of 3
points costing 100 cents, reversed one point at a time:

| Reversal | Cumulative refund | Refund |
|---|---|---|
| 1st | round(33.33) = 33 | 33 |
| 2nd | round(66.67) = 67 | 34 |
| 3rd | 100 | 33 |

If an award cost or a refund rounds to zero cents, the journal has no EUR postings and
its points postings are still written.

## Prices and time

- Prices are append-only rows with an `effective_from`. The latest one not after the
  award applies, so there can be no gaps or overlaps between prices.
- The award and its journal both store the price used.
- Periods are UTC and half-open: `[from, to)`.
- A reversal belongs to the period in which it happens, not to that of the award.

## Balances

Each buyer and member account has a stored balance, updated in the same transaction as
its postings. The postings are the source of truth and the stored balance is derived
from them. It provides a row to lock, a constraint against negative balances, and
something for the nightly reconciliation to check. Statements read only postings.

The other accounts have no stored balance: every award would have to lock the same row.

## Locking

Every operation acquires locks in this order:

1. Idempotency key
2. Award (reversals only)
3. Buyer account
4. Member account

A journal takes its timestamp from the database clock after the buyer account is
locked. A statement takes a shared lock on the same account before reading. It
therefore waits for any operation in progress, and no journal can later appear in a
period that has already been reported.

## Idempotency

Keys are unique per buyer and stored with a fingerprint of the request, in the same
transaction as the operation.

| Situation | Result |
|---|---|
| Same key, same payload | The original result, with no new journal |
| Same key, different payload | Conflict |
| The first attempt failed | The key is free, for example to retry after a top-up |

## Database constraints

| Rule | Enforcement |
|---|---|
| Journals balance in each book | Deferred constraint trigger, checked at commit |
| Journals and postings are immutable | Triggers rejecting update, delete and truncate |
| Posting amounts are positive | Check constraint |
| A posting has the unit of its account | Composite foreign key on account and unit |
| Balances are not negative | Check constraint on the stored balance |
| Reversed points stay within the award | Check constraint on the award |
| One outcome per idempotency key | Unique index on buyer and key |
| One price per buyer and moment | Unique index on buyer and `effective_from` |
