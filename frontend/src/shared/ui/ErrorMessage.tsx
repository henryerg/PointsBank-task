import { Button } from './Button.tsx'

interface ErrorMessageProps {
  message: string
  onRetry?: () => void
  retryLabel?: string
  isRetrying?: boolean
}

export function ErrorMessage({
  message,
  onRetry,
  retryLabel = 'Try again',
  isRetrying = false,
}: ErrorMessageProps) {
  return (
    <div role="alert" className="rounded-md border border-red-300 bg-red-50 p-4 text-red-900">
      <p>{message}</p>
      {onRetry && (
        <div className="mt-3">
          <Button variant="secondary" onClick={onRetry} disabled={isRetrying}>
            {retryLabel}
          </Button>
        </div>
      )}
    </div>
  )
}
