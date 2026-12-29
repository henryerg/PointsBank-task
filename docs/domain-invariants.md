# Domain invariants

The financial model and the rules that hold across contexts.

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
| Finalized statement | The statement of a closed period, stored as an immutable document |
| Discrepancy | A rule of the ledger that the reconciliation found broken |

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
the points reversed.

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
- `refund = round_half_even(C × cumulative points reversed / P) − already refunded`,
  calculated with integers. It does not involve the price, so a later price cannot affect it.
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

**Consequence:** each award is rounded on its own, so a buyer can split a large award into
many that cost nothing. At 0.004 EUR per point, 1,000 awards of 1 point are free, while one
award of 1,000 points costs 4 EUR. See `DECISIONS.md`.

## Prices and time

Prices are append-only rows with an `effective_from`. The one in force is the latest
effective at or before the moment in question, so prices cannot overlap.

| Case | Result |
|---|---|
| No price effective yet | `no_price_in_force`; the buyer cannot award |
| Second price for the same moment | `price_already_scheduled`, even if the price is equal |
| Price effective before now | `effective_in_past`, because awards may have used the earlier one |

Scheduling a price takes the same lock as an award of that buyer. An award before it is
dated earlier than the new price, and one after it sees the new price, so the price of an
award is always the one in force at `awarded_at`.

An award stores the ID and the exact value of its price.

## Statements

A period is a number of whole UTC days, from 1 to 366, and half-open: `[from, to)`. December
2026 is `from` 2026-12-01 `to` 2027-01-01.

`closing balance = opening balance + top-ups − awards + reversals`

- Every amount is read from ledger postings. Awards and reversals come through Issuance, because
  those of zero cents have no posting on the buyer's account but still belong on the statement.
- The opening and closing balances are summed from the postings separately. If the entries do not
  explain the difference, there is no statement: `statement_inconsistent`.
- An entry shows the price of its award. It is a description; the amount is not calculated from it.
- A reversal belongs to the period in which it happens and shows the price of its award.
- Entries are sorted by time, then by ID.

| Status | Period | Figures |
|---|---|---|
| `open` | Has not ended | What happened so far |
| `closed` | Has ended | Final, read from the ledger |
| `finalized` | Has ended | Final, read from the stored document |

Finalizing is allowed once per buyer and period, and only after the period has ended. Periods of
different finalized statements may overlap: each is correct on its own.

### Why nothing can be missing from a period

A journal is dated after its transaction has locked the buyer's balance, and holds that lock
until it commits. A statement takes the same lock and then reads the clock. From then on:

1. every journal dated before that moment has been committed, and
2. every journal still to come will be dated at or after it.

A statement reads nothing dated later, so its queries agree with each other without a snapshot.
Reading a statement releases the lock at once. Finalizing keeps it until the statement is stored.

Finalizing also closes the buyer's account until the end of the period
(`ledger_account_balances.closed_until`). PostgreSQL then rejects postings to it that are dated
earlier, and `Ledger.lock_accounts/1` never returns an earlier time. Finalized statements
therefore do not depend on a clock that is never set back. No function accepts a date for a
top-up, award or reversal, so none can be backdated.

Until a period is finalized, both statements above assume that the clock of the database is not
set back. If it is, a journal can be dated before one that was committed earlier: the statement of
a closed period can still gain an entry, and a repeated top-up can report another balance. No
balance becomes wrong, because balances do not depend on dates.

## Reconciliation

Every night `Ledger.check_integrity/0` checks the ledger with queries that share no code with the
domain or the constraints:

| Rule | Holds when |
|---|---|
| `journal_without_postings` | Every journal has postings |
| `unbalanced_journal` | Debits equal credits in every journal and unit |
| `stored_balance_differs` | Every stored balance exists and equals its postings |
| `negative_balance` | No buyer or member balance is below zero, stored or summed |
| `liabilities_differ_from_assets` | Invariants 1 and 2 hold |
| `reversed_more_than_awarded` | Reversals stay within the points and cost of their award |

All checks read one *repeatable read* snapshot. Journals posted meanwhile are not blocked and not
visible, so they cannot look like drift.

The result is stored in `reconciliations` with the journals and accounts concerned and the
expected and actual figures, and discrepancies are logged as an error. Nothing is repaired:
which side is wrong is a decision for a person.

## Balances

Each buyer and member account has a stored balance in `ledger_account_balances`, updated
in the same transaction as its postings. The postings are the source of truth and the
stored balance is derived from them. It provides a row to lock, a constraint against negative balances, and
something for the nightly reconciliation to check. Statements read only postings.

The reconciliation reports every stored balance that is missing or differs from its postings.
`Ledger.rebuild_balances/0` recomputes all of them.

The other accounts have no stored balance: every award would have to lock the same row.

## Awards and reversals

The `awards` and `reversals` tables contain no points and no money. They say who was
involved, which price applied and which journal recorded it. Points, costs and refunds are
read from that journal, so they cannot disagree with the ledger. Neither table is ever
updated: what remains of an award is calculated from its reversals.

A reversal names only the award. Its buyer, member and cost are those of the award.

## Transactions and locking

Top-ups, awards, reversals and price changes are each one transaction, at PostgreSQL's
default isolation level, *read committed*. At this level every query sees what was
committed before the query began, so a value read after waiting for a lock is current.
Values that a decision depends on are read only after the lock that protects them.

Locks are acquired in this order:

| Order | Lock | Top-up | Award | Reversal | Price change | Statement |
|---|---|---|---|---|---|---|
| 1 | Idempotency key | yes | yes | yes | | |
| 2 | Award | | | yes | | |
| 3 | Stored balance of the buyer account | yes | yes | yes | yes | yes |
| 4 | Stored balance of the member account | | yes | yes | | |

`Ledger.lock_accounts/1` takes 3 and 4 in one query. It then reads the database clock, and
that one time is used for choosing the price, for the award and for the journal. A buyer's
journals are therefore dated in the order in which they changed the balance.

- **Deadlocks:** two operations can only wait for each other if they take the same locks in
  a different order, which this rules out. If PostgreSQL ever reported one, the
  transaction would be rolled back and the request could be repeated with the same key.
- **Overspending:** operations of one buyer take turns, so each sees the balance left by
  the previous one.
- **Over-reversal:** reversals of one award take turns. The buyer lock already ensures
  this. The award lock states the rule where it belongs and does not rely on that.
- **Lost updates:** stored balances are changed by adding to them, not by replacing them.
- **Contention:** different buyers wait for each other only while awarding to the same
  member. The programme's own accounts are never locked.
- **Statements:** see [above](#why-nothing-can-be-missing-from-a-period). While a statement is
  being finalized, that buyer's other operations wait. The constraint trigger for closed accounts
  takes a shared lock on rows that the operation has already locked.

`Ledger.rebuild_balances/0` is the exception: it locks the whole balance table. It is meant
for repairs.

## Idempotency

A key belongs to one buyer and one operation: top-up, award or reversal. The first step of
the transaction inserts the key with a fingerprint of the request and the ID that the new
record will have. All of it commits together, so an existing key always belongs to an
operation that succeeded.

The fingerprint is a SHA-256 of the validated request: the buyer, the operation, and

| Operation | Fields |
|---|---|
| Top-up | `amount_cents` |
| Award | `membership_number` in its canonical form, `points` |
| Reversal | `award_id`, `points` |

| Situation | Result |
|---|---|
| Same key, same request | The original result, read from the stored record. Nothing is written |
| Same key, different request | `idempotency_conflict` |
| Same key while the first request is running | Waits for it, then one of the two above |
| The request was invalid | The key was never claimed and can be used again |
| The operation was rejected, for example for insufficient balance | The key was released and can be used again |
| The client got no answer | Repeating the request returns the result if it was committed, and performs it otherwise |

The original result includes nothing that changes later. A repeated top-up returns the
balance right after the original one, calculated from the postings.

Keys do not expire.

Finalizing a statement needs no key, because the buyer and the period already identify it.
Repeating the request returns the same statement.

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
| Balances are not negative | `Award.check_funds/2` and `Account.change_balance/2`, after locking | Check `balance_in_range` |
| Accounts, journals, postings, prices, awards, reversals, finalized statements and idempotency keys are immutable | No function changes them | Triggers reject update, delete and truncate |
| Nothing is added to a committed journal | No function does so | Trigger `journal_is_open` |
| Nothing is dated in a closed period | `Ledger.lock_accounts/1` | Trigger `posting_is_after_closed_period`, except for awards of zero cents, which post nothing to the buyer |
| One finalized statement per buyer and period | Buyer lock, then a lookup | Unique index |
| Only ended periods are finalized | `Statement.finalize/2` | Check `period_has_ended` |
| The totals of a statement add up | `StatementTotals.new/2` | Check `closing_balance_follows` |
| One price per buyer and moment | Unique index, reported as an error | Unique index |
| New prices do not apply to the past | `Price.validate_new/2` | Not enforced |
| Prices have at most 8 decimal places | `Price.validate_new/2` | Rounded by the column |
| Membership numbers are unique | Unique index, reported as an error | Unique index |
| Stored balances match the postings | `Ledger.post/3` is the only writer | Not enforced; the reconciliation finds differences |
| Reversals stay within the points and cost of the award | `Award.refund/2` | Trigger `reversal_is_within_original`, also for simultaneous transactions |
| A reversal involves the accounts of its award | `Exchange`, with the award's member | Same trigger |
| Only awards can be reversed | Reversals reference an award | Same trigger |
| A full reversal refunds the exact cost | `RefundAllocation` | Not enforced; only the upper limit is |
| One outcome per idempotency key | `Idempotency.claim/1` | Primary key |

The triggers do not stop a database superuser, who can disable them.
