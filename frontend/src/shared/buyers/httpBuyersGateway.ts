import { z } from 'zod'
import type { HttpClient } from '../http/httpClient.ts'
import type { BuyersGateway } from './BuyersGateway.ts'

const buyersSchema = z.object({ data: z.array(z.object({ id: z.string(), name: z.string() })) })

export function createHttpBuyersGateway(http: HttpClient): BuyersGateway {
  return {
    async listBuyers(signal) {
      const { data } = await http.get('/buyers', { schema: buyersSchema, signal })
      return data
    },
  }
}
