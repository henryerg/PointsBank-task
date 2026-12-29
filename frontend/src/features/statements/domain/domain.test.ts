import { expect, test } from 'vitest'
import { balanceEffect, canFinalize, type Statement, type StatementStatus } from './Statement.ts'
import { lastDayOf, periodOfDays, previousMonth } from './StatementPeriod.ts'

test('a period includes its last day and ends on the day after it', () => {
  const january = { from: '2026-01-01', to: '2026-02-01' }

  expect(periodOfDays('2026-01-01', '2026-01-31')).toEqual(january)
  expect(lastDayOf(january)).toBe('2026-01-31')
  expect(periodOfDays('2024-02-28', '2024-02-28')).toEqual({ from: '2024-02-28', to: '2024-02-29' })
})

test('a period has 1 to 366 days', () => {
  expect(periodOfDays('2024-01-01', '2024-12-31')).toEqual({ from: '2024-01-01', to: '2025-01-01' })
  expect(periodOfDays('2025-01-01', '2026-01-02')).toEqual({ problem: 'too_long' })
  expect(periodOfDays('2026-01-02', '2026-01-01')).toEqual({ problem: 'reversed' })
  expect(periodOfDays('', '2026-01-01')).toEqual({ problem: 'incomplete' })
})

test('the previous month is determined in UTC', () => {
  expect(previousMonth(new Date('2026-01-01T00:00:00Z'))).toEqual({
    from: '2025-12-01',
    to: '2026-01-01',
  })
  expect(previousMonth(new Date('2026-03-31T23:59:59Z'))).toEqual({
    from: '2026-02-01',
    to: '2026-03-01',
  })
})

test('only a closed statement can be finalized', () => {
  const canFinalizeWhen = (status: StatementStatus) => canFinalize({ status } as Statement)

  expect(canFinalizeWhen('open')).toBe(false)
  expect(canFinalizeWhen('closed')).toBe(true)
  expect(canFinalizeWhen('finalized')).toBe(false)
})

test('awards lower the balance, top-ups and reversals raise it', () => {
  const common = { id: 'e1', occurredAt: new Date(0), amountCents: 1 }
  const award = { membershipNumber: 'MEMBER0001', points: 1, eurPerPoint: '0.01' }

  expect(balanceEffect({ ...common, type: 'top_up' })).toBe('increase')
  expect(balanceEffect({ ...common, ...award, type: 'award' })).toBe('decrease')
  expect(balanceEffect({ ...common, ...award, type: 'reversal' })).toBe('increase')
})
