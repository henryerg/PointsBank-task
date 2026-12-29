import { z } from 'zod'
import { ApiError } from '../../../shared/http/ApiError.ts'
import type { HttpClient } from '../../../shared/http/httpClient.ts'
import { wire } from '../../../shared/http/wireFormats.ts'
import type { AwardsGateway } from '../application/AwardsGateway.ts'
import {
  InsufficientBalance,
  OperationConflict,
  ReversalExceedsRemaining,
} from '../domain/refusals.ts'
import {
  awardSchema,
  exceedsRemainingSchema,
  insufficientBalanceSchema,
  listedAwardSchema,
  reversalSchema,
  toAward,
  toAwardWithReversals,
  toReversal,
} from './awardDtos.ts'

const PAGE_SIZE = 10

const balanceResponse = z.object({ data: z.object({ balance_cents: wire.cents }) })
const awardResponse = z.object({ data: awardSchema })
const reversalResponse = z.object({ data: reversalSchema })
const awardListResponse = z.object({
  data: z.array(listedAwardSchema),
  next_cursor: z.string().nullable(),
})

export function createHttpAwardsGateway(http: HttpClient): AwardsGateway {
  return {
    async getPrepaidBalance(buyerId, signal) {
      const { data } = await http.get(`/buyers/${buyerId}/balance`, {
        schema: balanceResponse,
        signal,
      })
      return data.balance_cents
    },

    async listAwards(buyerId, cursor, signal) {
      const query = new URLSearchParams({ limit: String(PAGE_SIZE) })
      if (cursor) query.set('cursor', cursor)

      const page = await http.get(`/buyers/${buyerId}/awards?${query}`, {
        schema: awardListResponse,
        signal,
      })
      return { awards: page.data.map(toAwardWithReversals), nextCursor: page.next_cursor }
    },

    async awardPoints({ buyerId, membershipNumber, points }, idempotencyKey) {
      const { data } = await http
        .post(`/buyers/${buyerId}/awards`, {
          body: { membership_number: membershipNumber, points },
          idempotencyKey,
          schema: awardResponse,
        })
        .catch(rethrowRefusal)
      return toAward(data)
    },

    async reverseAward({ buyerId, awardId, points }, idempotencyKey) {
      const { data } = await http
        .post(`/buyers/${buyerId}/awards/${awardId}/reversals`, {
          body: { points },
          idempotencyKey,
          schema: reversalResponse,
        })
        .catch(rethrowRefusal)
      return toReversal(data)
    },
  }
}

/** Turns the refusals that the domain knows into its own errors. */
function rethrowRefusal(error: unknown): never {
  if (error instanceof ApiError) {
    if (error.code === 'idempotency_conflict') throw new OperationConflict()

    if (error.code === 'insufficient_balance') {
      const details = insufficientBalanceSchema.safeParse(error.details)
      if (details.success) {
        throw new InsufficientBalance(details.data.required_cents, details.data.available_cents)
      }
    }

    if (error.code === 'reversal_exceeds_remaining') {
      const details = exceedsRemainingSchema.safeParse(error.details)
      if (details.success) throw new ReversalExceedsRemaining(details.data.remaining_points)
    }
  }
  throw error
}
