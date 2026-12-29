import { type QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { useState } from 'react'
import { AwardsPage } from '../features/awards/ui/AwardsPage.tsx'
import { StatementsPage } from '../features/statements/ui/StatementsPage.tsx'
import { BuyerSelect } from '../shared/buyers/BuyerSelect.tsx'
import type { Dependencies } from './composition.ts'
import { type Page, pages, useCurrentPage } from './useCurrentPage.ts'

interface AppProps {
  dependencies: Dependencies
  queryClient: QueryClient
}

export function App({ dependencies, queryClient }: AppProps) {
  const page = useCurrentPage()
  // Kept here so that the buyer stays selected when the operator changes the page.
  const [buyerId, setBuyerId] = useState('')

  return (
    <QueryClientProvider client={queryClient}>
      <div className="min-h-screen bg-slate-50 text-slate-900">
        <Header page={page} />
        <main className="mx-auto max-w-5xl space-y-6 px-4 py-8">
          <h1 className="text-2xl font-semibold">{pages[page]}</h1>
          <BuyerSelect gateway={dependencies.buyers} buyerId={buyerId} onSelect={setBuyerId} />
          {buyerId === '' ? (
            <p className="text-slate-600">Select a buyer to continue.</p>
          ) : page === 'awards' ? (
            <AwardsPage
              // A new buyer starts with empty forms.
              key={buyerId}
              gateway={dependencies.awards}
              operationKeys={dependencies.operationKeys}
              buyerId={buyerId}
            />
          ) : (
            <StatementsPage key={buyerId} gateway={dependencies.statements} buyerId={buyerId} />
          )}
        </main>
      </div>
    </QueryClientProvider>
  )
}

function Header({ page }: { page: Page }) {
  return (
    <header className="border-b border-slate-200 bg-white">
      <div className="mx-auto flex max-w-5xl flex-wrap items-center gap-x-8 gap-y-2 px-4 py-3">
        <p className="text-lg font-semibold">PointsBank</p>
        <nav aria-label="Main" className="flex gap-2">
          {(Object.keys(pages) as Page[]).map((name) => (
            <a
              key={name}
              href={`#${name}`}
              aria-current={name === page ? 'page' : undefined}
              className="rounded-md px-3 py-2 text-sm font-medium text-slate-600 hover:bg-slate-100 aria-[current=page]:bg-slate-200 aria-[current=page]:text-slate-900"
            >
              {pages[name]}
            </a>
          ))}
        </nav>
      </div>
    </header>
  )
}
