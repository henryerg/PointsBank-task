import { useState } from 'react'
import { isOutcomeUnknown } from '../../../shared/http/ApiError.ts'
import { Button } from '../../../shared/ui/Button.tsx'
import { ErrorMessage } from '../../../shared/ui/ErrorMessage.tsx'
import type { StatementsGateway } from '../application/StatementsGateway.ts'
import { useFinalizeStatement } from '../application/useStatement.ts'
import type { StatementPeriod } from '../domain/StatementPeriod.ts'

interface FinalizeStatementProps {
  gateway: StatementsGateway
  buyerId: string
  period: StatementPeriod
}

export function FinalizeStatement({ gateway, buyerId, period }: FinalizeStatementProps) {
  const [isConfirming, setIsConfirming] = useState(false)
  const finalization = useFinalizeStatement(gateway, buyerId, period)

  if (!isConfirming) {
    return <Button onClick={() => setIsConfirming(true)}>Finalize statement</Button>
  }

  return (
    <div className="space-y-4 rounded-md bg-slate-100 p-4">
      <p>
        Finalize this statement? It is stored permanently and the buyer is notified by email. This
        cannot be undone.
      </p>
      {finalization.error && (
        <ErrorMessage
          message={
            isOutcomeUnknown(finalization.error)
              ? 'We could not confirm whether the statement was finalized. Trying again is safe: it cannot be finalized twice.'
              : finalization.error.message
          }
        />
      )}
      <div className="flex flex-wrap gap-3">
        <Button onClick={() => finalization.mutate()} disabled={finalization.isPending}>
          {finalization.isPending
            ? 'Finalizing…'
            : finalization.error
              ? 'Try again'
              : 'Confirm finalization'}
        </Button>
        <Button
          variant="secondary"
          onClick={() => setIsConfirming(false)}
          disabled={finalization.isPending}
        >
          Cancel
        </Button>
      </div>
    </div>
  )
}
