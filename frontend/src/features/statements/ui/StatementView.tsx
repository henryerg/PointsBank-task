import {
  formatCents,
  formatPoints,
  formatPrice,
} from '../../../shared/money/formatMoney.ts'
import { formatDateTime } from '../../../shared/time/formatDateTime.ts'
import { Figure } from '../../../shared/ui/Figure.tsx'
import {
  balanceEffect,
  type Statement,
  type StatementEntry,
  type StatementStatus,
  type StatementTotals,
} from '../domain/Statement.ts'

const statusExplanations: Record<StatementStatus, string> = {
  open: 'Open: the period has not ended, so entries can still be added.',
  closed: 'Closed: the figures are final, but the statement has not been finalized.',
  finalized: 'Finalized: this statement is stored permanently.',
}

const entryLabels: Record<StatementEntry['type'], string> = {
  top_up: 'Top-up',
  award: 'Award',
  reversal: 'Reversal',
}

export function StatementView({ statement }: { statement: Statement }) {
  return (
    <div className="space-y-6">
      <p className="text-slate-600">
        {statusExplanations[statement.status]} Figures as of {formatDateTime(statement.asOf)}.
      </p>
      <Totals totals={statement.totals} />
      {statement.entries.length === 0 ? (
        <p className="text-slate-600">There are no entries in this period.</p>
      ) : (
        <EntriesTable entries={statement.entries} />
      )}
    </div>
  )
}

function Totals({ totals }: { totals: StatementTotals }) {
  return (
    <dl className="grid grid-cols-2 gap-4 sm:grid-cols-5">
      <Figure label="Opening balance">{formatCents(totals.openingBalanceCents)}</Figure>
      <Figure label="Top-ups">+{formatCents(totals.topUpsCents)}</Figure>
      <Figure label="Awards">−{formatCents(totals.awardsCents)}</Figure>
      <Figure label="Reversals">+{formatCents(totals.reversalsCents)}</Figure>
      <Figure label="Closing balance">{formatCents(totals.closingBalanceCents)}</Figure>
    </dl>
  )
}

function EntriesTable({ entries }: { entries: StatementEntry[] }) {
  return (
    // Focusable, so that the keyboard can scroll it on a narrow screen.
    <section aria-label="Statement entries" tabIndex={0} className="overflow-x-auto">
      <table className="w-full text-left text-sm whitespace-nowrap">
        <thead className="border-b border-slate-300 text-slate-600">
          <tr>
            <th scope="col" className="py-2 pr-4 font-medium">Time</th>
            <th scope="col" className="py-2 pr-4 font-medium">Type</th>
            <th scope="col" className="py-2 pr-4 font-medium">Member</th>
            <th scope="col" className="py-2 pr-4 text-right font-medium">Points</th>
            <th scope="col" className="py-2 pr-4 text-right font-medium">Price of the award</th>
            <th scope="col" className="py-2 text-right font-medium">Amount</th>
          </tr>
        </thead>
        <tbody className="divide-y divide-slate-200 tabular-nums">
          {entries.map((entry) => (
            <EntryRow key={entry.id} entry={entry} />
          ))}
        </tbody>
      </table>
    </section>
  )
}

function EntryRow({ entry }: { entry: StatementEntry }) {
  const award = entry.type === 'top_up' ? null : entry

  return (
    <tr>
      <td className="py-2 pr-4">{formatDateTime(entry.occurredAt)}</td>
      <td className="py-2 pr-4">{entryLabels[entry.type]}</td>
      <td className="py-2 pr-4">{award?.membershipNumber}</td>
      <td className="py-2 pr-4 text-right">{award && formatPoints(award.points)}</td>
      <td className="py-2 pr-4 text-right">{award && formatPrice(award.eurPerPoint)}</td>
      <td className="py-2 text-right">
        {balanceEffect(entry) === 'increase' ? '+' : '−'}
        {formatCents(entry.amountCents)}
      </td>
    </tr>
  )
}
