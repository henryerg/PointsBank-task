import { type QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { useState } from 'react'
import { BuyerSelect } from '../shared/buyers/BuyerSelect.tsx'
import type { Dependencies } from './composition.ts'

interface AppProps {
  dependencies: Dependencies
  queryClient: QueryClient
}

export function App({ dependencies, queryClient }: AppProps) {
  const [buyerId, setBuyerId] = useState('')

  return (
    <QueryClientProvider client={queryClient}>
      <div className="min-h-screen bg-slate-50 text-slate-900">
        <Header />
        <main className="mx-auto max-w-5xl space-y-6 px-4 py-8">
          <BuyerSelect gateway={dependencies.buyers} buyerId={buyerId} onSelect={setBuyerId} />
          {buyerId === '' && <p className="text-slate-600">Select a buyer to continue.</p>}
        </main>
      </div>
    </QueryClientProvider>
  )
}

function Header() {
  return (
    <header className="border-b border-slate-200 bg-white">
      <div className="mx-auto max-w-5xl px-4 py-3">
        <h1 className="text-lg font-semibold">PointsBank</h1>
      </div>
    </header>
  )
}
