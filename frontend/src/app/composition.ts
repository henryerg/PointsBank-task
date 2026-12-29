import { createHttpAwardsGateway } from '../features/awards/infrastructure/httpAwardsGateway.ts'
import { createHttpStatementsGateway } from '../features/statements/infrastructure/httpStatementsGateway.ts'
import { createHttpBuyersGateway } from '../shared/buyers/httpBuyersGateway.ts'
import { createHttpClient } from '../shared/http/httpClient.ts'
import { OperationKeys } from '../shared/operation/OperationKeys.ts'

/** Connects the features to their adapters. Nothing else knows which adapters are used. */
export function composeDependencies(apiBaseUrl: string) {
  const http = createHttpClient(apiBaseUrl)

  return {
    buyers: createHttpBuyersGateway(http),
    awards: createHttpAwardsGateway(http),
    statements: createHttpStatementsGateway(http),
    operationKeys: new OperationKeys(),
  }
}

export type Dependencies = ReturnType<typeof composeDependencies>
