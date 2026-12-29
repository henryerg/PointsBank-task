import { QueryClient } from '@tanstack/react-query'
import { isOutcomeUnknown } from '../shared/http/ApiError.ts'

/**
 * Requests are repeated once if there was no usable answer, and never if the API refused
 * them. For awards and reversals this is safe because a retry has the same idempotency key.
 */
export function createQueryClient(retryDelayMs = 1_000): QueryClient {
  const retryPolicy = {
    retry: (failures: number, error: Error) => failures < 1 && isOutcomeUnknown(error),
    retryDelay: retryDelayMs,
    // Otherwise a request made without a connection waits silently instead of failing.
    networkMode: 'always' as const,
  }

  return new QueryClient({
    defaultOptions: {
      queries: retryPolicy,
      mutations: retryPolicy,
    },
  })
}
