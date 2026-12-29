import { expect, test } from 'vitest'
import { OperationKeys } from './OperationKeys.ts'

const content = { buyerId: 'b1', membershipNumber: 'MEMBER0001', points: 100 }

test('keeps the key of an operation until it is answered', () => {
  const keys = new OperationKeys()
  const key = keys.begin('award', content)

  expect(key).toMatch(/^[0-9a-f]{32}$/)
  expect(keys.begin('award', { ...content })).toBe(key)

  keys.settle('award', content)
  expect(keys.begin('award', content)).not.toBe(key)
})

test('gives different content and different operations their own keys', () => {
  const keys = new OperationKeys()
  const key = keys.begin('award', content)

  expect(keys.begin('award', { ...content, points: 101 })).not.toBe(key)
  expect(keys.begin('reversal', content)).not.toBe(key)
  // Trying something else does not forget the unanswered operation.
  expect(keys.begin('award', content)).toBe(key)
})
