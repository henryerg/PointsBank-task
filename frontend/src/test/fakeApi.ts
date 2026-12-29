import { vi } from 'vitest'

export interface RecordedRequest {
  method: string
  path: string
  query: Record<string, string>
  body: unknown
  idempotencyKey: string | null
}

type Reply = Response | Error | Promise<Response>
type Handler = (request: RecordedRequest) => Reply

export const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } })

export const refusal = (status: number, code: string, message: string, details?: unknown) =>
  json({ error: { code, message, details } }, status)

/** What `fetch` throws when the time limit of a request passes. */
export const timeout = () => new DOMException('The operation timed out.', 'TimeoutError')

/**
 * Replaces the network. Everything on this side of it, including the HTTP client and the
 * mapping of responses, is the real code.
 */
export function fakeApi() {
  const handlers = new Map<string, Handler>()
  const requests: RecordedRequest[] = []

  vi.stubGlobal('fetch', async (input: string, init: RequestInit) => {
    const url = new URL(input, 'http://localhost')
    const request: RecordedRequest = {
      method: init.method ?? 'GET',
      path: url.pathname.replace('/api/v1', ''),
      query: Object.fromEntries(url.searchParams),
      body: typeof init.body === 'string' ? JSON.parse(init.body) : undefined,
      idempotencyKey: new Headers(init.headers).get('idempotency-key'),
    }
    requests.push(request)

    const handler = handlers.get(`${request.method} ${request.path}`)
    if (!handler) throw new Error(`No fake reply for ${request.method} ${request.path}`)

    const reply = await handler(request)
    // Not `instanceof Error`: the DOMException of jsdom is not one.
    if (!(reply instanceof Response)) throw reply
    return reply
  })

  return {
    /** Answers with each reply in turn, and with the last one from then on. */
    on(route: string, ...replies: Handler[]) {
      let next = 0
      handlers.set(route, (request) => {
        const reply = replies[Math.min(next++, replies.length - 1)]
        if (!reply) throw new Error(`No replies given for ${route}`)
        return reply(request)
      })
    },
    requestsTo: (route: string) =>
      requests.filter((request) => `${request.method} ${request.path}` === route),
  }
}
