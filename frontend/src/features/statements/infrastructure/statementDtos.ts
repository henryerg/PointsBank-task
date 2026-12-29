import { z } from 'zod'
import { wire } from '../../../shared/http/wireFormats.ts'
import type { Statement, StatementEntry } from '../domain/Statement.ts'

const commonFields = { id: z.string(), occurred_at: wire.timestamp, amount_cents: wire.cents }

const entrySchema = z.discriminatedUnion('type', [
  z.object({ ...commonFields, type: z.literal('top_up') }),
  z.object({
    ...commonFields,
    type: z.enum(['award', 'reversal']),
    membership_number: z.string(),
    points: wire.points,
    eur_per_point: wire.price,
  }),
])

export const statementSchema = z.object({
  status: z.enum(['open', 'closed', 'finalized']),
  period: z.object({ from: wire.date, to: wire.date }),
  as_of: wire.timestamp,
  totals: z.object({
    opening_balance_cents: wire.cents,
    top_ups_cents: wire.cents,
    awards_cents: wire.cents,
    reversals_cents: wire.cents,
    closing_balance_cents: wire.cents,
  }),
  entries: z.array(entrySchema),
})

export function toStatement(dto: z.infer<typeof statementSchema>): Statement {
  return {
    status: dto.status,
    period: dto.period,
    asOf: new Date(dto.as_of),
    totals: {
      openingBalanceCents: dto.totals.opening_balance_cents,
      topUpsCents: dto.totals.top_ups_cents,
      awardsCents: dto.totals.awards_cents,
      reversalsCents: dto.totals.reversals_cents,
      closingBalanceCents: dto.totals.closing_balance_cents,
    },
    entries: dto.entries.map(toEntry),
  }
}

function toEntry(dto: z.infer<typeof entrySchema>): StatementEntry {
  const common = {
    id: dto.id,
    occurredAt: new Date(dto.occurred_at),
    amountCents: dto.amount_cents,
  }
  if (dto.type === 'top_up') return { ...common, type: dto.type }

  return {
    ...common,
    type: dto.type,
    membershipNumber: dto.membership_number,
    points: dto.points,
    eurPerPoint: dto.eur_per_point,
  }
}
