import { type FormEvent, type ReactNode, useState } from 'react'
import { formatCents, formatPoints } from '../../../shared/money/formatMoney.ts'
import type { OperationKeys } from '../../../shared/operation/OperationKeys.ts'
import { Button } from '../../../shared/ui/Button.tsx'
import { TextField } from '../../../shared/ui/TextField.tsx'
import type { AwardsGateway } from '../application/AwardsGateway.ts'
import { useReverseAward } from '../application/useAwards.ts'
import {
  type AwardWithReversals,
  canReverse,
  isReversible,
  remainingPoints,
} from '../domain/Award.ts'
import { parsePoints } from '../domain/Points.ts'
import { OperationError } from './OperationError.tsx'

interface ReversalFormProps {
  gateway: AwardsGateway
  operationKeys: OperationKeys
  buyerId: string
  award: AwardWithReversals
  onClose: () => void
}

/** Lets the operator choose how much to reverse, and asks for confirmation before sending. */
export function ReversalForm({
  gateway,
  operationKeys,
  buyerId,
  award,
  onClose,
}: ReversalFormProps) {
  const [extent, setExtent] = useState<'full' | 'partial'>('full')
  const [pointsInput, setPointsInput] = useState('')
  const [showProblems, setShowProblems] = useState(false)
  // Fixed at the review, so that a refreshed award cannot change what was confirmed.
  const [reviewedPoints, setReviewedPoints] = useState<number | null>(null)
  const reversal = useReverseAward(gateway, operationKeys, buyerId)

  const remaining = remainingPoints(award)
  const points = extent === 'full' ? remaining : parsePoints(pointsInput)
  const isValid = points !== null && canReverse(award, points)

  function review(event: FormEvent) {
    event.preventDefault()
    setShowProblems(!isValid)
    if (isValid) setReviewedPoints(points)
  }

  function goBack() {
    setReviewedPoints(null)
    reversal.clear()
  }

  if (reversal.result) {
    return (
      <Box>
        <p role="status" className="font-medium text-green-800">
          {formatPoints(reversal.result.points)} reversed.{' '}
          {formatCents(reversal.result.refundCents)} refunded to the prepaid balance.
        </p>
        <Button variant="secondary" onClick={onClose}>
          Close
        </Button>
      </Box>
    )
  }

  if (reviewedPoints !== null) {
    const confirm = () => reversal.submit({ buyerId, awardId: award.id, points: reviewedPoints })

    return (
      <Box>
        <p>
          Reverse <strong>{formatPoints(reviewedPoints)}</strong> of the{' '}
          {formatPoints(award.points)} awarded to member {award.membershipNumber}? The refund is
          based on the original cost of {formatCents(award.costCents)}. This cannot be undone.
        </p>
        {reversal.error && (
          <OperationError error={reversal.error} operation="reversal" onRetry={confirm} />
        )}
        <div className="flex flex-wrap gap-3">
          {!reversal.error && (
            <Button onClick={confirm} disabled={reversal.isPending}>
              {reversal.isPending ? 'Reversing…' : 'Confirm reversal'}
            </Button>
          )}
          <Button variant="secondary" onClick={goBack} disabled={reversal.isPending}>
            Back
          </Button>
        </div>
      </Box>
    )
  }

  // Someone else may have reversed the rest in the meantime.
  if (!isReversible(award)) {
    return (
      <Box>
        <p>This award has no points left to reverse.</p>
        <Button variant="secondary" onClick={onClose}>
          Close
        </Button>
      </Box>
    )
  }

  return (
    <form noValidate onSubmit={review}>
      <Box>
        <fieldset className="space-y-2">
          <legend className="mb-2 font-medium">How many points should be reversed?</legend>
          <label className="flex items-center gap-2">
            <input
              type="radio"
              name="extent"
              checked={extent === 'full'}
              onChange={() => setExtent('full')}
            />
            All remaining ({formatPoints(remaining)})
          </label>
          <label className="flex items-center gap-2">
            <input
              type="radio"
              name="extent"
              checked={extent === 'partial'}
              onChange={() => setExtent('partial')}
            />
            Some of them
          </label>
        </fieldset>
        {extent === 'partial' && (
          <div className="max-w-xs">
            <TextField
              label="Points to reverse"
              value={pointsInput}
              onChange={setPointsInput}
              autoComplete="off"
              inputMode="numeric"
              hint={`At most ${formatPoints(remaining)}`}
              error={
                showProblems && !isValid
                  ? `Enter a whole number of points, from 1 to ${remaining}.`
                  : null
              }
            />
          </div>
        )}
        <div className="flex flex-wrap gap-3">
          <Button type="submit">Review reversal</Button>
          <Button variant="secondary" onClick={onClose}>
            Cancel
          </Button>
        </div>
      </Box>
    </form>
  )
}

function Box({ children }: { children: ReactNode }) {
  return <div className="space-y-4 rounded-md bg-slate-100 p-4">{children}</div>
}
