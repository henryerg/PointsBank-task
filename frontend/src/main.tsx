import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import { App } from './app/App.tsx'
import { composeDependencies } from './app/composition.ts'
import { createQueryClient } from './app/queryClient.ts'
import './index.css'

const rootElement = document.getElementById('root')

if (!rootElement) {
  throw new Error('Missing #root element in index.html')
}

// Same origin by default: Vite and nginx both pass /api on to the backend.
const dependencies = composeDependencies(import.meta.env.VITE_API_BASE_URL ?? '/api/v1')
const queryClient = createQueryClient()

createRoot(rootElement).render(
  <StrictMode>
    <App dependencies={dependencies} queryClient={queryClient} />
  </StrictMode>,
)
