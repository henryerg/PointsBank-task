import type { Statement } from '../domain/Statement.ts'
import type { StatementPeriod } from '../domain/StatementPeriod.ts'

/** What the statements feature needs from the backend. */
export interface StatementsGateway {
  readStatement(
    buyerId: string,
    period: StatementPeriod,
    signal?: AbortSignal,
  ): Promise<Statement>
  /** Repeating it returns the same statement, so it needs no idempotency key. */
  finalizeStatement(buyerId: string, period: StatementPeriod): Promise<Statement>
}
