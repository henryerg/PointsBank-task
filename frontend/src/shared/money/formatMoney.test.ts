import { expect, test } from 'vitest'
import { formatCents, formatPoints, formatPrice } from './formatMoney.ts'

test.each([
  [0, '€0.00'],
  [1, '€0.01'],
  [99, '€0.99'],
  [100, '€1.00'],
  [170, '€1.70'],
  [123_456, '€1,234.56'],
  [-5, '−€0.05'],
  [-123_456, '−€1,234.56'],
])('formats %i cents as %s', (cents, expected) => {
  expect(formatCents(cents)).toBe(expected)
})

test('is exact for the largest amounts, where dividing by 100 is not', () => {
  expect(formatCents(Number.MAX_SAFE_INTEGER)).toBe('€90,071,992,547,409.91')
  expect(formatCents(9_007_199_254_740_899)).toBe('€90,071,992,547,408.99')
})

test.each([0.5, Number.NaN, Number.MAX_SAFE_INTEGER + 1])('refuses %d', (cents) => {
  expect(() => formatCents(cents)).toThrow(RangeError)
})

test('shows a price with all its decimal places', () => {
  expect(formatPrice('0.00000001')).toBe('€0.00000001 per point')
})

test('formats points', () => {
  expect(formatPoints(1)).toBe('1 point')
  expect(formatPoints(12_000)).toBe('12,000 points')
})
