import { expect, test } from 'vitest'
import { createHttpClient } from '../../../shared/http/httpClient.ts'
import { fakeApi, json, refusal } from '../../../test/fakeApi.ts'
import {
  InsufficientBalance,
  OperationConflict,
  ReversalExceedsRemaining,
} from '../domain/refusals.ts'
import { createHttpAwardsGateway } from './httpAwardsGateway.ts'

const gateway = createHttpAwardsGateway(createHttpClient('/api/v1'))

const awardDto = {
  id: 'a1',
  buyer_id: 'b1',
  membership_number: 'MEMBER0001',
  points: 200,
  currency: 'EUR',
  cost_cents: 170,
  eur_per_point: '0.0085',
  price_id: 'p1',
  awarded_at: '2026-01-10T09:00:00.123456Z',
}

const award = {
  id: 'a1',
  membershipNumber: 'MEMBER0001',
  points: 200,
  costCents: 170,
  eurPerPoint: '0.0085',
  awardedAt: new Date('2026-01-10T09:00:00.123Z'),
}

test('maps a page of awards with their reversals', async () => {
  const api = fakeApi()
  const reversals = [
    {
      id: 'r1',
      award_id: 'a1',
      points: 50,
      currency: 'EUR',
      refund_cents: 42,
      reversed_at: '2026-01-11T09:00:00.000000Z',
    },
  ]
  api.on('GET /buyers/b1/awards', () =>
    json({ data: [{ ...awardDto, remaining_points: 150, reversals }], next_cursor: 'a1' }),
  )

  expect(await gateway.listAwards('b1', 'a0')).toEqual({
    awards: [
      {
        ...award,
        reversals: [
          { id: 'r1', points: 50, refundCents: 42, reversedAt: new Date('2026-01-11T09:00:00Z') },
        ],
      },
    ],
    nextCursor: 'a1',
  })
  expect(api.requestsTo('GET /buyers/b1/awards')[0]?.query).toEqual({ limit: '10', cursor: 'a0' })
})

test('sends an award in the format of the API and maps the answer', async () => {
  const api = fakeApi()
  api.on('POST /buyers/b1/awards', () => json({ data: awardDto }, 201))

  const command = { buyerId: 'b1', membershipNumber: 'MEMBER0001', points: 200 }
  expect(await gateway.awardPoints(command, 'key-1')).toEqual(award)
  expect(api.requestsTo('POST /buyers/b1/awards')).toMatchObject([
    { body: { membership_number: 'MEMBER0001', points: 200 }, idempotencyKey: 'key-1' },
  ])
})

test('refuses amounts that are not whole cents', async () => {
  fakeApi().on('GET /buyers/b1/balance', () => json({ data: { balance_cents: 10.5 } }))

  await expect(gateway.getPrepaidBalance('b1')).rejects.toMatchObject({ kind: 'invalid_response' })
})

test('turns refusals into errors of the domain', async () => {
  const api = fakeApi()
  const reply = (code: string, status: number, details?: unknown) =>
    api.on('POST /buyers/b1/awards/a1/reversals', () => refusal(status, code, 'No.', details))
  const reverse = () => gateway.reverseAward({ buyerId: 'b1', awardId: 'a1', points: 5 }, 'key')

  reply('insufficient_balance', 422, { required_cents: 170, available_cents: 100 })
  await expect(reverse()).rejects.toEqual(new InsufficientBalance(170, 100))

  reply('reversal_exceeds_remaining', 422, { remaining_points: 3 })
  await expect(reverse()).rejects.toEqual(new ReversalExceedsRemaining(3))

  reply('idempotency_conflict', 409)
  await expect(reverse()).rejects.toBeInstanceOf(OperationConflict)

  reply('award_not_found', 404)
  await expect(reverse()).rejects.toMatchObject({ kind: 'rejected', code: 'award_not_found' })
})
