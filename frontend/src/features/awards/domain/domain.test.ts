import { describe, expect, test } from 'vitest'
import {
  type AwardWithReversals,
  canReverse,
  isReversible,
  remainingPoints,
  reversalStatus,
  reversedPoints,
} from './Award.ts'
import { parseMembershipNumber } from './MembershipNumber.ts'
import { parsePoints } from './Points.ts'

function awardWith(...reversed: number[]): AwardWithReversals {
  return {
    id: 'a1',
    membershipNumber: 'MEMBER0001',
    points: 200,
    costCents: 170,
    eurPerPoint: '0.0085',
    awardedAt: new Date('2026-01-10T09:00:00Z'),
    reversals: reversed.map((points, index) => ({
      id: `r${index}`,
      points,
      refundCents: 1,
      reversedAt: new Date('2026-01-11T09:00:00Z'),
    })),
  }
}

describe('an award', () => {
  test.each([
    [[], 0, 200, 'not_reversed'],
    [[50, 30], 80, 120, 'partly_reversed'],
    [[50, 150], 200, 0, 'fully_reversed'],
  ] as const)('with reversals of %j', (reversals, reversed, remaining, status) => {
    const award = awardWith(...reversals)

    expect(reversedPoints(award)).toBe(reversed)
    expect(remainingPoints(award)).toBe(remaining)
    expect(isReversible(award)).toBe(remaining > 0)
    expect(reversalStatus(award)).toBe(status)
  })

  test('can be reversed by 1 point up to what remains', () => {
    const award = awardWith(50)

    expect([1, 150].map((points) => canReverse(award, points))).toEqual([true, true])
    expect([0, -1, 1.5, 151].map((points) => canReverse(award, points))).toEqual(
      Array(4).fill(false),
    )
  })
})

test('points are positive whole numbers written in digits', () => {
  expect(parsePoints(' 100 ')).toBe(100)
  expect(parsePoints('9007199254740991')).toBe(Number.MAX_SAFE_INTEGER)

  for (const input of ['', ' ', '0', '-1', '1.5', '1.0', '1e3', '1,000', 'ten', '9007199254740992']) {
    expect(parsePoints(input)).toBeNull()
  }
})

test('membership numbers are 6 to 20 letters and digits, in capitals', () => {
  expect(parseMembershipNumber(' ab123456 ')).toBe('AB123456')

  for (const input of ['', 'AB123', 'A'.repeat(21), 'AB 123456', 'AB-123456', 'ÄB123456', 'maß123456', 'mıa123456']) {
    expect(parseMembershipNumber(input)).toBeNull()
  }
})
