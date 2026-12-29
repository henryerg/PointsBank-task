import type { Award, AwardWithReversals, Reversal } from '../domain/Award.ts'

export interface AwardCommand {
  buyerId: string
  membershipNumber: string
  points: number
}

export interface ReversalCommand {
  buyerId: string
  awardId: string
  points: number
}

export interface AwardPage {
  awards: AwardWithReversals[]
  nextCursor: string | null
}

/**
 * What the awards feature needs from the backend.
 *
 * Refusals that the operator can act on are thrown as the errors in `domain/refusals.ts`.
 */
export interface AwardsGateway {
  getPrepaidBalance(buyerId: string, signal?: AbortSignal): Promise<number>
  listAwards(buyerId: string, cursor: string | null, signal?: AbortSignal): Promise<AwardPage>
  awardPoints(command: AwardCommand, idempotencyKey: string): Promise<Award>
  reverseAward(command: ReversalCommand, idempotencyKey: string): Promise<Reversal>
}
