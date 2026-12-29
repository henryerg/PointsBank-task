import { expect, test, vi } from 'vitest'
import { z } from 'zod'
import { fakeApi, json, refusal, timeout } from '../../test/fakeApi.ts'
import { isOutcomeUnknown } from './ApiError.ts'
import { createHttpClient } from './httpClient.ts'

const schema = z.object({ data: z.string() })
const http = createHttpClient('/api/v1')

function post() {
  return http.post('/things', { body: { a: 1 }, idempotencyKey: 'key-1', schema })
}

test('sends JSON with the idempotency key and returns the parsed response', async () => {
  const api = fakeApi()
  api.on('POST /things', () => json({ data: 'done' }, 201))

  await expect(post()).resolves.toEqual({ data: 'done' })
  expect(api.requestsTo('POST /things')).toMatchObject([
    { body: { a: 1 }, idempotencyKey: 'key-1' },
  ])
})

test('uses the configured address', async () => {
  const fetch = vi.fn(async (_url: string) => json({ data: 'done' }))
  vi.stubGlobal('fetch', fetch)

  await createHttpClient('https://api.example/v1').get('/things', { schema })
  expect(fetch.mock.calls[0]?.[0]).toBe('https://api.example/v1/things')
})

test('a refusal has the code, message and details of the API, and changed nothing', async () => {
  fakeApi().on('POST /things', () => refusal(422, 'too_small', 'Too small.', { minimum: 5 }))

  const error = await post().catch((reason: unknown) => reason)
  expect(error).toMatchObject({
    kind: 'rejected',
    code: 'too_small',
    message: 'Too small.',
    details: { minimum: 5 },
  })
  expect(isOutcomeUnknown(error)).toBe(false)
})

test.each([
  ['a timeout', () => timeout(), 'no_response'],
  ['a lost connection', () => new TypeError('Failed to fetch'), 'no_response'],
  ['an error page of the proxy', () => new Response('<html>', { status: 504 }), 'server_error'],
  ['a success that cannot be read', () => json({ data: 5 }), 'invalid_response'],
  ['a success that is not JSON', () => new Response('ok'), 'invalid_response'],
])('after %s the outcome is unknown', async (_name, reply, kind) => {
  fakeApi().on('POST /things', reply)

  const error = await post().catch((reason: unknown) => reason)
  expect(error).toMatchObject({ kind })
  expect(isOutcomeUnknown(error)).toBe(true)
})

test('a request cancelled by its caller is not reported as a failure of the API', async () => {
  const controller = new AbortController()
  fakeApi().on('GET /things', () => {
    controller.abort()
    return new DOMException('Aborted', 'AbortError')
  })

  await expect(http.get('/things', { schema, signal: controller.signal })).rejects.toMatchObject({
    name: 'AbortError',
  })
})
