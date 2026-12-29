import { render } from '@testing-library/react'
import { userEvent } from '@testing-library/user-event'
import { App } from '../app/App.tsx'
import { composeDependencies } from '../app/composition.ts'
import { createQueryClient } from '../app/queryClient.ts'

/** Renders the whole application as `main.tsx` does, with retries that do not wait. */
export function renderApp(page: 'awards' | 'statements' = 'awards') {
  window.location.hash = page
  render(<App dependencies={composeDependencies('/api/v1')} queryClient={createQueryClient(0)} />)
  return userEvent.setup()
}
