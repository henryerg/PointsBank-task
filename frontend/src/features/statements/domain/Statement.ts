import type { StatementPeriod } from './StatementPeriod.ts'

/**
 * - `open`: the period has not ended, so entries can still be added.
 * - `closed`: the period has ended and the figures are final.
 * - `finalized`: closed, and stored as an immutable document.
 */
export type StatementStatus = 'open' | 'closed' | 'finalized'

/** The figures of the backend. They are displayed, never calculated here. */
export interface StatementTotals {
  openingBalanceCents: number
  topUpsCents: number
  awardsCents: number
  reversalsCents: number
  closingBalanceCents: number
}

export type StatementEntry = {
  id: string
  occurredAt: Date
  amountCents: number
} & (
  | { type: 'top_up' }
  | {
      type: 'award' | 'reversal'
      membershipNumber: string
      points: number
      /** The price of the award, also for its reversals. */
      eurPerPoint: string
    }
)

export interface Statement {
  status: StatementStatus
  period: StatementPeriod
  asOf: Date
  totals: StatementTotals
  entries: StatementEntry[]
}

export function canFinalize(statement: Statement): boolean {
  return statement.status === 'closed'
}

/** Whether an entry raises or lowers the prepaid balance. */
export function balanceEffect(entry: StatementEntry): 'increase' | 'decrease' {
  return entry.type === 'award' ? 'decrease' : 'increase'
}
