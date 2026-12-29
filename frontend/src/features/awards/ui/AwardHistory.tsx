import { useState } from 'react'
import { formatCents, formatPoints, formatPrice } from '../../../shared/money/formatMoney.ts'
import type { OperationKeys } from '../../../shared/operation/OperationKeys.ts'
import { formatDateTime } from '../../../shared/time/formatDateTime.ts'
import { Button } from '../../../shared/ui/Button.tsx'
import { ErrorMessage } from '../../../shared/ui/ErrorMessage.tsx'
import { Figure } from '../../../shared/ui/Figure.tsx'
import { Loading } from '../../../shared/ui/Loading.tsx'
import type { AwardsGateway } from '../application/AwardsGateway.ts'
import { useAwardHistory } from '../application/useAwards.ts'
import {
  type AwardWithReversals,
  isReversible,
  type ReversalStatus,
  remainingPoints,
  reversalStatus,
  reversedPoints,
} from '../domain/Award.ts'
import { ReversalForm } from './ReversalForm.tsx'

const statusLabels: Record<ReversalStatus, string> = {
  not_reversed: 'Awarded',
  partly_reversed: 'Partly reversed',
  fully_reversed: 'Fully reversed',
}

interface AwardHistoryProps {
  gateway: AwardsGateway
  operationKeys: OperationKeys
  buyerId: string
}

export function AwardHistory({ gateway, operationKeys, buyerId }: AwardHistoryProps) {
  const [reversingId, setReversingId] = useState<string | null>(null)
  const history = useAwardHistory(gateway, buyerId)

  if (history.isPending) return <Loading label="Loading awards" />
  if (history.isError && !history.data) {
    return <ErrorMessage message={history.error.message} onRetry={() => void history.refetch()} />
  }

  const awards = history.data.pages.flatMap((page) => page.awards)
  if (awards.length === 0) {
    return <p className="text-slate-600">This buyer has not awarded any points yet.</p>
  }

  return (
    <div className="space-y-4">
      <ul className="divide-y divide-slate-200">
        {awards.map((award) => (
          <li key={award.id} className="space-y-4 py-4 first:pt-0">
            <AwardSummary award={award} />
            {award.id === reversingId ? (
              <ReversalForm
                gateway={gateway}
                operationKeys={operationKeys}
                buyerId={buyerId}
                award={award}
                onClose={() => setReversingId(null)}
              />
            ) : (
              isReversible(award) && (
                <Button
                  variant="secondary"
                  aria-label={`Reverse award of ${formatPoints(award.points)} to ${award.membershipNumber}`}
                  onClick={() => setReversingId(award.id)}
                >
                  Reverse
                </Button>
              )
            )}
          </li>
        ))}
      </ul>
      {history.isError && (
        <ErrorMessage message={history.error.message} onRetry={() => void history.refetch()} />
      )}
      {history.hasNextPage && (
        <Button
          variant="secondary"
          disabled={history.isFetching}
          onClick={() => void history.fetchNextPage()}
        >
          {history.isFetchingNextPage ? 'Loading…' : 'Show older awards'}
        </Button>
      )}
    </div>
  )
}

function AwardSummary({ award }: { award: AwardWithReversals }) {
  return (
    <>
      <div className="flex flex-wrap justify-between gap-2">
        <h3 className="font-medium">Member {award.membershipNumber}</h3>
        <p className="text-sm text-slate-600">
          {statusLabels[reversalStatus(award)]} · {formatDateTime(award.awardedAt)}
        </p>
      </div>
      <dl className="grid grid-cols-2 gap-4 sm:grid-cols-5">
        <Figure label="Awarded">{formatPoints(award.points)}</Figure>
        <Figure label="Reversed">{formatPoints(reversedPoints(award))}</Figure>
        <Figure label="Remaining">{formatPoints(remainingPoints(award))}</Figure>
        <Figure label="Charged">{formatCents(award.costCents)}</Figure>
        <Figure label="Price">{formatPrice(award.eurPerPoint)}</Figure>
      </dl>
    </>
  )
}
