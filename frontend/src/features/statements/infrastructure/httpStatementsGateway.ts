import { z } from 'zod'
import type { HttpClient } from '../../../shared/http/httpClient.ts'
import type { StatementsGateway } from '../application/StatementsGateway.ts'
import { statementSchema, toStatement } from './statementDtos.ts'

const statementResponse = z.object({ data: statementSchema })

export function createHttpStatementsGateway(http: HttpClient): StatementsGateway {
  return {
    async readStatement(buyerId, { from, to }, signal) {
      const query = new URLSearchParams({ from, to })
      const { data } = await http.get(`/buyers/${buyerId}/statements?${query}`, {
        schema: statementResponse,
        signal,
      })
      return toStatement(data)
    },

    async finalizeStatement(buyerId, { from, to }) {
      const { data } = await http.post(`/buyers/${buyerId}/statements`, {
        body: { from, to },
        schema: statementResponse,
      })
      return toStatement(data)
    },
  }
}
