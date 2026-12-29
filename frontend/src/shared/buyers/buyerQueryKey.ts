/** Everything cached about a buyer starts with this key, so it can be refreshed together. */
export function buyerQueryKey(buyerId: string) {
  return ['buyer', buyerId] as const
}
