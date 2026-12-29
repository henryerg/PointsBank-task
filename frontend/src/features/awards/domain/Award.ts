/** Points given to a member and paid by a buyer, at the price in force at that moment. */
export interface Award {
  id: string
  membershipNumber: string
  points: number
  costCents: number
  eurPerPoint: string
  awardedAt: Date
}

/** The undoing of some or all points of one award. */
export interface Reversal {
  id: string
  points: number
  refundCents: number
  reversedAt: Date
}

/** An award together with what has happened to it since. */
export interface AwardWithReversals extends Award {
  reversals: Reversal[]
}

export function reversedPoints(award: AwardWithReversals): number {
  return award.reversals.reduce((sum, reversal) => sum + reversal.points, 0)
}

export function remainingPoints(award: AwardWithReversals): number {
  return award.points - reversedPoints(award)
}

export function isReversible(award: AwardWithReversals): boolean {
  return remainingPoints(award) > 0
}

export type ReversalStatus = 'not_reversed' | 'partly_reversed' | 'fully_reversed'

export function reversalStatus(award: AwardWithReversals): ReversalStatus {
  if (!isReversible(award)) return 'fully_reversed'
  return award.reversals.length > 0 ? 'partly_reversed' : 'not_reversed'
}

/** Whether this many points can still be reversed. The backend has the final say. */
export function canReverse(award: AwardWithReversals, points: number): boolean {
  return Number.isSafeInteger(points) && points > 0 && points <= remainingPoints(award)
}
