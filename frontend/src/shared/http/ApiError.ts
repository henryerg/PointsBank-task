/**
 * - `rejected`: the API refused the request (4xx), so nothing was changed.
 * - `server_error`: the API or its proxy failed (5xx).
 * - `no_response`: the connection failed or the time limit passed.
 * - `invalid_response`: the response did not have the agreed format.
 */
export type ApiErrorKind = 'rejected' | 'server_error' | 'no_response' | 'invalid_response'

interface ApiErrorInfo {
  code?: string
  details?: unknown
  cause?: unknown
}

export class ApiError extends Error {
  readonly kind: ApiErrorKind
  readonly code: string | undefined
  readonly details: unknown

  constructor(kind: ApiErrorKind, message: string, info: ApiErrorInfo = {}) {
    super(message, { cause: info.cause })
    this.name = 'ApiError'
    this.kind = kind
    this.code = info.code
    this.details = info.details
  }
}

/** Whether the request may have taken effect although it failed. */
export function isOutcomeUnknown(error: unknown): boolean {
  return error instanceof ApiError && error.kind !== 'rejected'
}
