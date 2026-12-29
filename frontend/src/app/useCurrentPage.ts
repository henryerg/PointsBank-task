import { useSyncExternalStore } from 'react'

export const pages = { awards: 'Awards', statements: 'Statements' } as const
export type Page = keyof typeof pages

/** The page named after the `#` of the address. Awards is the default. */
export function useCurrentPage(): Page {
  return useSyncExternalStore(subscribe, currentPage)
}

function subscribe(onChange: () => void) {
  window.addEventListener('hashchange', onChange)
  return () => window.removeEventListener('hashchange', onChange)
}

function currentPage(): Page {
  return window.location.hash === '#statements' ? 'statements' : 'awards'
}
