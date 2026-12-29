/** The buyer's prepaid balance does not cover the cost of an award. */
export class InsufficientBalance extends Error {
  readonly requiredCents: number
  readonly availableCents: number

  constructor(requiredCents: number, availableCents: number) {
    super('The prepaid balance does not cover the cost of the award.')
    this.name = 'InsufficientBalance'
    this.requiredCents = requiredCents
    this.availableCents = availableCents
  }
}

/** The award has fewer points left than the reversal asked for. */
export class ReversalExceedsRemaining extends Error {
  readonly remainingPoints: number

  constructor(remainingPoints: number) {
    super('The award has fewer points left to reverse.')
    this.name = 'ReversalExceedsRemaining'
    this.remainingPoints = remainingPoints
  }
}

/** The idempotency key belongs to a request with different content. */
export class OperationConflict extends Error {
  constructor() {
    super('This operation conflicts with an earlier one.')
    this.name = 'OperationConflict'
  }
}
