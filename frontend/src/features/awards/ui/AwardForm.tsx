import { type FormEvent, useState } from 'react'
import { formatCents, formatPoints, formatPrice } from '../../../shared/money/formatMoney.ts'
import type { OperationKeys } from '../../../shared/operation/OperationKeys.ts'
import { Button } from '../../../shared/ui/Button.tsx'
import { Figure } from '../../../shared/ui/Figure.tsx'
import { TextField } from '../../../shared/ui/TextField.tsx'
import type { AwardsGateway } from '../application/AwardsGateway.ts'
import { useAwardPoints } from '../application/useAwards.ts'
import type { Award } from '../domain/Award.ts'
import { parseMembershipNumber } from '../domain/MembershipNumber.ts'
import { parsePoints } from '../domain/Points.ts'
import { OperationError } from './OperationError.tsx'

interface AwardFormProps {
  gateway: AwardsGateway
  operationKeys: OperationKeys
  buyerId: string
}

export function AwardForm({ gateway, operationKeys, buyerId }: AwardFormProps) {
  const [membershipInput, setMembershipInput] = useState('')
  const [pointsInput, setPointsInput] = useState('')
  const [showProblems, setShowProblems] = useState(false)
  const award = useAwardPoints(gateway, operationKeys, buyerId)

  const membershipNumber = parseMembershipNumber(membershipInput)
  const points = parsePoints(pointsInput)

  function edit(change: () => void) {
    change()
    award.clear()
  }

  function submit() {
    if (membershipNumber === null || points === null) {
      setShowProblems(true)
      return
    }
    setShowProblems(false)
    award.submit({ buyerId, membershipNumber, points })
  }

  function startAnother() {
    setMembershipInput('')
    setPointsInput('')
    award.clear()
  }

  if (award.result) return <AwardConfirmation award={award.result} onDone={startAnother} />

  return (
    <form
      noValidate
      className="space-y-4"
      onSubmit={(event: FormEvent) => {
        event.preventDefault()
        submit()
      }}
    >
      <div className="grid gap-4 sm:grid-cols-2">
        <TextField
          label="Membership number"
          value={membershipInput}
          onChange={(value) => edit(() => setMembershipInput(value))}
          disabled={award.isPending}
          autoComplete="off"
          hint="6 to 20 letters and digits"
          error={
            showProblems && membershipNumber === null
              ? 'Enter a membership number of 6 to 20 letters and digits.'
              : null
          }
        />
        <TextField
          label="Points"
          value={pointsInput}
          onChange={(value) => edit(() => setPointsInput(value))}
          disabled={award.isPending}
          autoComplete="off"
          inputMode="numeric"
          hint="A whole number"
          error={
            showProblems && points === null ? 'Enter a whole number of points, at least 1.' : null
          }
        />
      </div>
      {award.error && <OperationError error={award.error} operation="award" onRetry={submit} />}
      <Button type="submit" disabled={award.isPending}>
        {award.isPending ? 'Awarding…' : 'Award points'}
      </Button>
    </form>
  )
}

function AwardConfirmation({ award, onDone }: { award: Award; onDone: () => void }) {
  return (
    <div className="space-y-4">
      <p role="status" className="font-medium text-green-800">
        {formatPoints(award.points)} awarded to member {award.membershipNumber}.
      </p>
      <dl className="grid gap-4 sm:grid-cols-3">
        <Figure label="Charged">{formatCents(award.costCents)}</Figure>
        <Figure label="Applied price">{formatPrice(award.eurPerPoint)}</Figure>
        <Figure label="Award ID">{award.id}</Figure>
      </dl>
      <Button variant="secondary" onClick={onDone}>
        Make another award
      </Button>
    </div>
  )
}
