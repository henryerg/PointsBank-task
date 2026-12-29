import type { OperationKeys } from '../../../shared/operation/OperationKeys.ts'
import { Panel } from '../../../shared/ui/Panel.tsx'
import type { AwardsGateway } from '../application/AwardsGateway.ts'
import { AwardForm } from './AwardForm.tsx'
import { AwardHistory } from './AwardHistory.tsx'
import { PrepaidBalance } from './PrepaidBalance.tsx'

interface AwardsPageProps {
  gateway: AwardsGateway
  operationKeys: OperationKeys
  buyerId: string
}

export function AwardsPage({ gateway, operationKeys, buyerId }: AwardsPageProps) {
  return (
    <div className="space-y-6">
      <Panel title="Award points">
        <div className="space-y-6">
          <PrepaidBalance gateway={gateway} buyerId={buyerId} />
          <AwardForm gateway={gateway} operationKeys={operationKeys} buyerId={buyerId} />
        </div>
      </Panel>
      <Panel title="Recent awards">
        <AwardHistory gateway={gateway} operationKeys={operationKeys} buyerId={buyerId} />
      </Panel>
    </div>
  )
}
