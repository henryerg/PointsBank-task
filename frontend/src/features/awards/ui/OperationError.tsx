import { isOutcomeUnknown } from '../../../shared/http/ApiError.ts'
import { formatCents, formatPoints } from '../../../shared/money/formatMoney.ts'
import { ErrorMessage } from '../../../shared/ui/ErrorMessage.tsx'
import {
  InsufficientBalance,
  OperationConflict,
  ReversalExceedsRemaining,
} from '../domain/refusals.ts'

interface OperationErrorProps {
  error: Error
  /** What the operator was doing: "award" or "reversal". */
  operation: string
  onRetry: () => void
}

/** Explains why an award or reversal failed, and offers to repeat it only if that is safe. */
export function OperationError({ error, operation, onRetry }: OperationErrorProps) {
  if (isOutcomeUnknown(error)) {
    return (
      <ErrorMessage
        message={`We could not confirm whether the ${operation} was recorded. Retrying is safe: it will not be recorded twice. If you change the details instead, check the recent awards first.`}
        onRetry={onRetry}
        retryLabel={`Retry the same ${operation}`}
      />
    )
  }

  return <ErrorMessage message={explain(error, operation)} />
}

function explain(error: Error, operation: string): string {
  if (error instanceof InsufficientBalance) {
    return `Insufficient prepaid balance: the award costs ${formatCents(error.requiredCents)}, but only ${formatCents(error.availableCents)} is available.`
  }
  if (error instanceof ReversalExceedsRemaining) {
    return `This award has only ${formatPoints(error.remainingPoints)} left to reverse. It may have been reversed by someone else.`
  }
  if (error instanceof OperationConflict) {
    return `This ${operation} conflicts with an earlier request and was not recorded. Check the recent awards before you submit it again.`
  }
  return error.message
}
