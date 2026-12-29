# Domain invariants

The financial model and the rules that hold across contexts.

**Status:** prices, the ledger, top-ups and balances are implemented. Awards, reversals,
idempotency and statements are designed here and marked *planned*.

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
| EUR | `programme_cash`: what buyers have paid in (asset) | Debit |
| EUR | `buyer_prepaid`, one per buyer (liability) | Credit |
| EUR | `member_obligation`: value owed to members (liability) | Credit |
| Points | `points_issued` (contra account) | Debit |
| Points | `member_points`, one per member | Credit |

## Postings

`C` is the award's cost in cents and `P` its points. `r` is a refund in cents and `p`
the points reversed. Only top-ups have an application workflow so far; tests post the
other journals directly.

| Event | EUR book | Points book |
|---|---|---|
| Top-up of `A` | Dr `programme_cash` A, Cr `buyer_prepaid` A | none |
| Award | Dr `buyer_prepaid` C, Cr `member_obligation` C | Dr `points_issued` P, Cr `member_points` P |
| Full reversal | Dr `member_obligation` C, Cr `buyer_prepaid` C | Dr `member_points` P, Cr `points_issued` P |
| Partial reversal | Dr `member_obligation` r, Cr `buyer_prepaid` r | Dr `member_points` p, Cr `points_issued` p |

## Invariants

1. `programme_cash = Σ buyer_prepaid + member_obligation`. Awards and reversals move
   value between the two liabilities, so only a top-up changes the total.
2. `points_issued = Σ member_points`.
3. Prepaid balances and points balances are never negative.
4. Journals and postings are never changed or deleted. A correction is a new journal.
5. The points reversed from an award never exceed the points awarded.
6. Reversing an award completely refunds exactly its original cost.
7. An award keeps its price. Later price changes do not affect it or its reversals.
8. A statement for a closed period always produces the same figures.

## Precision and rounding

- EUR postings are integer cents and points are integers. Both are at most 2^53 − 1
  (9,007,199,254,740,991), as is every stored balance. JavaScript represents that range
  exactly, so amounts are JSON numbers, and it fits a `bigint`.
- Prices are `eur_per_point`, `numeric(12,8)`: more than zero, less than 10,000 EUR, with
  at most 8 decimal places. A more precise price is rejected, not rounded.
- `cost = round_half_even(points × eur_per_point × 100)`, rounded once per award. The
  product needs at most 31 digits and `Decimal` keeps 34, so only the final step rounds.
- Half to even means that 0.5 cents becomes 0 and 1.5 becomes 2. Over many awards, ties do
  not favour either side.
- *Planned:* `refund = round_half_even(C × cumulative points reversed / P) − already refunded`.
- Floats are never used. A float amount or price is rejected.

Rounding the cumulative refund prevents differences from adding up. For an award of 3
points costing 100 cents, reversed one point at a time:

| Reversal | Cumulative refund | Refund |
|---|---|---|
| 1st | round(33.33) = 33 | 33 |
| 2nd | round(66.67) = 67 | 34 |
| 3rd | 100 | 33 |

If an award cost or a refund rounds to zero cents, the journal has no EUR postings and
its points postings are still written. A top-up of zero is rejected.

## Prices and time

Prices are append-only rows with an `effective_from`. The one in force is the latest
effective at or before the moment in question, so prices cannot overlap.

| Case | Result |
|---|---|
| No price effective yet | `no_price_in_force`; the buyer cannot award |
| Second price for the same moment | `price_already_scheduled`, even if the price is equal |
| Price effective before now | `effective_in_past`, because awards may have used the earlier one |

A price scheduled for this very moment can commit just after an award that used the
previous one. The price stored with the award decides.

- *Planned:* the award and its journal both store the price used.
- Periods are UTC and half-open: `[from, to)`.
- A reversal belongs to the period in which it happens, not to that of the award.

## Balances

Each buyer and member account has a stored balance in `ledger_account_balances`, updated
in the same transaction as its postings. The postings are the source of truth and the stored balance is derived
from them. It provides a row to lock, a constraint against negative balances, and
something for the nightly reconciliation to check. Statements read only postings.

`Ledger.list_balance_discrepancies/0` returns every stored balance that is missing or
differs from its postings. The planned nightly job will report its result.
`Ledger.rebuild_balances/0` recomputes all of them.

The other accounts have no stored balance: every award would have to lock the same row.

## Locking

Every operation acquires locks in this order:

1. Idempotency key (*planned*)
2. Award, for reversals only (*planned*)
3. Stored balance of the buyer account
4. Stored balance of the member account

A journal takes its timestamp from the database clock after these locks are held, so a
buyer's journals are dated in the order in which they changed the balance. *Planned:* a
statement takes a shared lock on the buyer's stored balance before reading. It
therefore waits for any operation in progress, and no journal can later appear in a
period that has already been reported.

## Idempotency

*Planned.* **Until it exists, a repeated top-up request is recorded twice.**

Keys are unique per buyer and stored with a fingerprint of the request, in the same
transaction as the operation.

| Situation | Result |
|---|---|
| Same key, same payload | The original result, with no new journal |
| Same key, different payload | Conflict |
| The first attempt failed | The key is free, for example to retry after a top-up |

## Who enforces what

The domain rejects invalid operations with a reason the caller can act on. PostgreSQL
rejects whatever reaches it anyway, for example from a bug or a manual query.

| Rule | Domain | PostgreSQL |
|---|---|---|
| Journals balance in each book | `Journal.new/2` | Deferred trigger `journal_is_balanced`, at commit |
| Journals have postings | `Journal.new/2` | Same trigger |
| Amounts are positive and in range | `MonetaryAmount`, `PointsQuantity`, `Posting` | Check `amount_in_range` |
| A posting has the unit of its account | `Posting.new/3` | Foreign key on account and unit |
| An account has the unit and owner its type requires | `Account` derives the unit; only `Ledger` opens accounts | Check `type_has_its_unit_and_ownership` |
| Balances are not negative | `Account.change_balance/2`, after locking | Check `balance_in_range` |
| Accounts, journals, postings and prices are immutable | No function changes them | Triggers reject update, delete and truncate |
| Nothing is added to a committed journal | No function does so | Trigger `journal_is_open` |
| One price per buyer and moment | Unique index, reported as an error | Unique index |
| New prices do not apply to the past | `Price.validate_new/2` | Not enforced |
| Prices have at most 8 decimal places | `Price.validate_new/2` | Rounded by the column |
| Membership numbers are unique | Unique index, reported as an error | Unique index |
| Stored balances match the postings | `Ledger.post/1` is the only writer | Not enforced; discrepancies can be listed |
| *Planned:* reversed points stay within the award | Issuance | Check on the award |
| *Planned:* one outcome per idempotency key | Idempotency module | Unique index |

The triggers do not stop a database superuser, who can disable them.
