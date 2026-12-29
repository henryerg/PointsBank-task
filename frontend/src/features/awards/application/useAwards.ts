import { useInfiniteQuery, useQuery, useQueryClient } from '@tanstack/react-query'
import { buyerQueryKey } from '../../../shared/buyers/buyerQueryKey.ts'
import type { OperationKeys } from '../../../shared/operation/OperationKeys.ts'
import { useFinancialOperation } from '../../../shared/operation/useFinancialOperation.ts'
import type { AwardsGateway } from './AwardsGateway.ts'

export function usePrepaidBalance(gateway: AwardsGateway, buyerId: string) {
  return useQuery({
    queryKey: [...buyerQueryKey(buyerId), 'balance'],
    queryFn: ({ signal }) => gateway.getPrepaidBalance(buyerId, signal),
  })
}

export function useAwardHistory(gateway: AwardsGateway, buyerId: string) {
  return useInfiniteQuery({
    queryKey: [...buyerQueryKey(buyerId), 'awards'],
    queryFn: ({ pageParam, signal }) => gateway.listAwards(buyerId, pageParam, signal),
    initialPageParam: null as string | null,
    getNextPageParam: (page) => page.nextCursor,
  })
}

export function useAwardPoints(gateway: AwardsGateway, keys: OperationKeys, buyerId: string) {
  return useFinancialOperation({
    name: 'award',
    keys,
    perform: gateway.awardPoints,
    onPossibleChange: useRefreshBuyer(buyerId),
  })
}

export function useReverseAward(gateway: AwardsGateway, keys: OperationKeys, buyerId: string) {
  return useFinancialOperation({
    name: 'reversal',
    keys,
    perform: gateway.reverseAward,
    onPossibleChange: useRefreshBuyer(buyerId),
  })
}

function useRefreshBuyer(buyerId: string) {
  const queryClient = useQueryClient()
  return () => void queryClient.invalidateQueries({ queryKey: buyerQueryKey(buyerId) })
}
