import { useMutation } from '@tanstack/react-query'
import { useRef } from 'react'
import { isOutcomeUnknown } from '../http/ApiError.ts'
import type { OperationKeys } from './OperationKeys.ts'

interface FinancialOperation<Content, Result> {
  /** Distinguishes operations whose content could look alike. */
  name: string
  keys: OperationKeys
  perform: (content: Content, idempotencyKey: string) => Promise<Result>
  /** Called whenever balances may have changed, also if the outcome is unknown. */
  onPossibleChange: () => void
}

/**
 * Sends an operation that moves money or points so that it happens at most once.
 *
 * The key is chosen once per submission, so automatic retries repeat it.
 */
export function useFinancialOperation<Content, Result>({
  name,
  keys,
  perform,
  onPossibleChange,
}: FinancialOperation<Content, Result>) {
  // State changes only after the next render, which is too late for a double click.
  const inProgress = useRef(false)

  const mutation = useMutation({
    mutationFn: ({ content, key }: { content: Content; key: string }) => perform(content, key),
    onSuccess: (_result, { content }) => {
      keys.settle(name, content)
      onPossibleChange()
    },
    onError: (error, { content }) => {
      if (isOutcomeUnknown(error)) onPossibleChange()
      else keys.settle(name, content)
    },
    onSettled: () => {
      inProgress.current = false
    },
  })

  function submit(content: Content) {
    if (inProgress.current) return
    inProgress.current = true
    mutation.mutate({ content, key: keys.begin(name, content) })
  }

  return {
    submit,
    /** Forgets the displayed result or error. */
    clear: mutation.reset,
    isPending: mutation.isPending,
    result: mutation.data,
    error: mutation.error,
  }
}
