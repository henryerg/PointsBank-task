import { z } from 'zod'
import { ApiError } from './ApiError.ts'

const TIMEOUT_MS = 15_000

const errorBodySchema = z.object({
  error: z.object({ code: z.string(), message: z.string(), details: z.unknown().optional() }),
})

interface RequestOptions<T> {
  /** The agreed format of the response body. */
  schema: z.ZodType<T>
  /** Cancels the request, for example when its result is no longer shown. */
  signal?: AbortSignal
}

interface PostOptions<T> extends RequestOptions<T> {
  body: unknown
  idempotencyKey?: string
}

export interface HttpClient {
  get<T>(path: string, options: RequestOptions<T>): Promise<T>
  post<T>(path: string, options: PostOptions<T>): Promise<T>
}

export function createHttpClient(baseUrl: string): HttpClient {
  async function send<T>(path: string, init: RequestInit, options: RequestOptions<T>): Promise<T> {
    const timeout = AbortSignal.timeout(TIMEOUT_MS)
    const signal = options.signal ? AbortSignal.any([options.signal, timeout]) : timeout

    let response: Response
    let text: string
    try {
      response = await fetch(baseUrl + path, { ...init, signal })
      text = await response.text()
    } catch (cause) {
      // Cancelled by the caller, which is not a failure.
      if (options.signal?.aborted) throw cause
      throw new ApiError('no_response', 'The server did not respond.', { cause })
    }

    const body = parseJson(text)
    if (!response.ok) throw toApiError(response.status, body)

    const parsed = options.schema.safeParse(body)
    if (!parsed.success) {
      throw new ApiError('invalid_response', 'The server sent an unexpected response.', {
        cause: parsed.error,
      })
    }
    return parsed.data
  }

  return {
    get: (path, options) =>
      send(path, { method: 'GET', headers: { accept: 'application/json' } }, options),

    post: (path, { body, idempotencyKey, ...options }) => {
      const headers = new Headers({
        accept: 'application/json',
        'content-type': 'application/json',
      })
      if (idempotencyKey) headers.set('idempotency-key', idempotencyKey)
      return send(path, { method: 'POST', headers, body: JSON.stringify(body) }, options)
    },
  }
}

function parseJson(text: string): unknown {
  try {
    return JSON.parse(text)
  } catch {
    return undefined
  }
}

function toApiError(status: number, body: unknown): ApiError {
  const kind = status >= 500 ? 'server_error' : 'rejected'
  const parsed = errorBodySchema.safeParse(body)

  return parsed.success
    ? new ApiError(kind, parsed.data.error.message, parsed.data.error)
    : new ApiError(kind, `The request failed with status ${status}.`)
}
