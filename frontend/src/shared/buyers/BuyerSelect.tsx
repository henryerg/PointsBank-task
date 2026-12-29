import { useQuery } from '@tanstack/react-query'
import { ErrorMessage } from '../ui/ErrorMessage.tsx'
import { Loading } from '../ui/Loading.tsx'
import { controlStyle } from '../ui/styles.ts'
import type { BuyersGateway } from './BuyersGateway.ts'

interface BuyerSelectProps {
  gateway: BuyersGateway
  buyerId: string
  onSelect: (buyerId: string) => void
}

export function BuyerSelect({ gateway, buyerId, onSelect }: BuyerSelectProps) {
  const buyers = useQuery({
    queryKey: ['buyers'],
    queryFn: ({ signal }) => gateway.listBuyers(signal),
  })

  if (buyers.isPending) return <Loading label="Loading buyers" />
  if (buyers.isError) {
    return <ErrorMessage message={buyers.error.message} onRetry={() => void buyers.refetch()} />
  }
  if (buyers.data.length === 0) return <p className="text-slate-600">There are no buyers yet.</p>

  return (
    <label className="block max-w-sm text-sm font-medium">
      Buyer
      <select
        className={controlStyle}
        value={buyerId}
        onChange={(event) => onSelect(event.target.value)}
      >
        <option value="" disabled>
          Select a buyer
        </option>
        {buyers.data.map((buyer) => (
          <option key={buyer.id} value={buyer.id}>
            {buyer.name}
          </option>
        ))}
      </select>
    </label>
  )
}
