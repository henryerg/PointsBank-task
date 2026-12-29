import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { buyerQueryKey } from '../../../shared/buyers/buyerQueryKey.ts'
import type { StatementPeriod } from '../domain/StatementPeriod.ts'
import type { StatementsGateway } from './StatementsGateway.ts'

export function useStatement(
  gateway: StatementsGateway,
  buyerId: string,
  period: StatementPeriod,
) {
  return useQuery({
    queryKey: statementQueryKey(buyerId, period),
    queryFn: ({ signal }) => gateway.readStatement(buyerId, period, signal),
  })
}

export function useFinalizeStatement(
  gateway: StatementsGateway,
  buyerId: string,
  period: StatementPeriod,
) {
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: () => gateway.finalizeStatement(buyerId, period),
    onSuccess: (statement) =>
      queryClient.setQueryData(statementQueryKey(buyerId, period), statement),
  })
}

function statementQueryKey(buyerId: string, period: StatementPeriod) {
  return [...buyerQueryKey(buyerId), 'statement', period.from, period.to]
}
