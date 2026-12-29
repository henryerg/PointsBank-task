/**
 * Reads a positive whole number of points typed by an operator, or null.
 *
 * Only digits are accepted: `1e3`, `1.0` and `1,000` could be meant differently.
 */
export function parsePoints(input: string): number | null {
  const text = input.trim()
  const points = Number(text)

  return /^\d+$/.test(text) && Number.isSafeInteger(points) && points > 0 ? points : null
}
