import type { Buyer } from './Buyer.ts'

export interface BuyersGateway {
  listBuyers(signal?: AbortSignal): Promise<Buyer[]>
}
