const grouping = new Intl.NumberFormat('en-IE')

/**
 * Formats whole cents as EUR.
 *
 * It works on the digits. Dividing by 100 would be wrong for the largest amounts, which a
 * float cannot hold with two decimal places.
 */
export function formatCents(cents: number): string {
  if (!Number.isSafeInteger(cents)) throw new RangeError(`Not a whole number of cents: ${cents}`)

  const digits = Math.abs(cents).toString().padStart(3, '0')
  const euros = grouping.format(BigInt(digits.slice(0, -2)))
  return `${cents < 0 ? '−' : ''}€${euros}.${digits.slice(-2)}`
}

/** Shows the exact price that the API sent. */
export function formatPrice(eurPerPoint: string): string {
  return `€${eurPerPoint} per point`
}

export function formatPoints(points: number): string {
  return `${grouping.format(points)} ${points === 1 ? 'point' : 'points'}`
}
