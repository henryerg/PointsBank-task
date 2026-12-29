import { useState } from 'react'
import { ErrorMessage } from '../../../shared/ui/ErrorMessage.tsx'
import { Loading } from '../../../shared/ui/Loading.tsx'
import { Panel } from '../../../shared/ui/Panel.tsx'
import type { StatementsGateway } from '../application/StatementsGateway.ts'
import { useStatement } from '../application/useStatement.ts'
import { canFinalize } from '../domain/Statement.ts'
import { lastDayOf, previousMonth, type StatementPeriod } from '../domain/StatementPeriod.ts'
import { FinalizeStatement } from './FinalizeStatement.tsx'
import { PeriodForm } from './PeriodForm.tsx'
import { StatementView } from './StatementView.tsx'

interface StatementsPageProps {
  gateway: StatementsGateway
  buyerId: string
}

export function StatementsPage({ gateway, buyerId }: StatementsPageProps) {
  const [initialPeriod] = useState(() => previousMonth(new Date()))
  const [period, setPeriod] = useState<StatementPeriod | null>(null)

  return (
    <div className="space-y-6">
      <Panel title="Statement period">
        <PeriodForm initialPeriod={initialPeriod} onSubmit={setPeriod} />
      </Panel>
      {period && (
        <Panel title={`Statement for ${period.from} to ${lastDayOf(period)}`}>
          <StatementForPeriod
            key={`${period.from} ${period.to}`}
            gateway={gateway}
            buyerId={buyerId}
            period={period}
          />
        </Panel>
      )}
    </div>
  )
}

function StatementForPeriod({
  gateway,
  buyerId,
  period,
}: StatementsPageProps & { period: StatementPeriod }) {
  const statement = useStatement(gateway, buyerId, period)

  if (statement.isPending) return <Loading label="Loading statement" />
  if (statement.isError) {
    return (
      <ErrorMessage message={statement.error.message} onRetry={() => void statement.refetch()} />
    )
  }

  return (
    <div className="space-y-6">
      <StatementView statement={statement.data} />
      {canFinalize(statement.data) && (
        <FinalizeStatement gateway={gateway} buyerId={buyerId} period={period} />
      )}
    </div>
  )
}
