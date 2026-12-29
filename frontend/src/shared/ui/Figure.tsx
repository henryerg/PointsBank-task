import type { ReactNode } from 'react'

/** A term and its value inside a `<dl>`. */
export function Figure({ label, children }: { label: string; children: ReactNode }) {
  return (
    <div>
      <dt className="text-sm text-slate-600">{label}</dt>
      <dd className="font-medium break-words tabular-nums">{children}</dd>
    </div>
  )
}
