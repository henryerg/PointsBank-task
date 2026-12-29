import { formatCents } from '../../../shared/money/formatMoney.ts'
import { ErrorMessage } from '../../../shared/ui/ErrorMessage.tsx'
import { Figure } from '../../../shared/ui/Figure.tsx'
import { Loading } from '../../../shared/ui/Loading.tsx'
import type { AwardsGateway } from '../application/AwardsGateway.ts'
import { usePrepaidBalance } from '../application/useAwards.ts'

export function PrepaidBalance({ gateway, buyerId }: { gateway: AwardsGateway; buyerId: string }) {
  const balance = usePrepaidBalance(gateway, buyerId)

  if (balance.isPending) return <Loading label="Loading balance" />
  if (balance.isError) {
    return <ErrorMessage message={balance.error.message} onRetry={() => void balance.refetch()} />
  }

  return (
    <dl>
      <Figure label="Available prepaid balance">{formatCents(balance.data)}</Figure>
    </dl>
  )
}
