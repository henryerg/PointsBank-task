import { z } from 'zod'
import { wire } from '../../../shared/http/wireFormats.ts'
import type { Award, AwardWithReversals, Reversal } from '../domain/Award.ts'

export const awardSchema = z.object({
  id: z.string(),
  membership_number: z.string(),
  points: wire.points,
  cost_cents: wire.cents,
  eur_per_point: wire.price,
  awarded_at: wire.timestamp,
})

export const reversalSchema = z.object({
  id: z.string(),
  points: wire.points,
  refund_cents: wire.cents,
  reversed_at: wire.timestamp,
})

export const listedAwardSchema = awardSchema.extend({ reversals: z.array(reversalSchema) })

export const insufficientBalanceSchema = z.object({
  required_cents: wire.cents,
  available_cents: wire.cents,
})

export const exceedsRemainingSchema = z.object({ remaining_points: z.int().nonnegative() })

export function toAward(dto: z.infer<typeof awardSchema>): Award {
  return {
    id: dto.id,
    membershipNumber: dto.membership_number,
    points: dto.points,
    costCents: dto.cost_cents,
    eurPerPoint: dto.eur_per_point,
    awardedAt: new Date(dto.awarded_at),
  }
}

export function toReversal(dto: z.infer<typeof reversalSchema>): Reversal {
  return {
    id: dto.id,
    points: dto.points,
    refundCents: dto.refund_cents,
    reversedAt: new Date(dto.reversed_at),
  }
}

export function toAwardWithReversals(dto: z.infer<typeof listedAwardSchema>): AwardWithReversals {
  return { ...toAward(dto), reversals: dto.reversals.map(toReversal) }
}
