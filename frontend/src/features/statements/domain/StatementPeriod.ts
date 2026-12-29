/** Whole UTC days as ISO dates, including `from` and excluding `to`, as in the backend. */
export interface StatementPeriod {
  from: string
  to: string
}

export type PeriodProblem = 'incomplete' | 'reversed' | 'too_long'

const MAX_DAYS = 366
const MS_PER_DAY = 86_400_000

/** Builds the period from its first to its last day, both included, as an operator says it. */
export function periodOfDays(
  firstDay: string,
  lastDay: string,
): StatementPeriod | { problem: PeriodProblem } {
  const first = toTime(firstDay)
  const last = toTime(lastDay)
  if (first === null || last === null) return { problem: 'incomplete' }

  const days = (last - first) / MS_PER_DAY + 1
  if (days < 1) return { problem: 'reversed' }
  if (days > MAX_DAYS) return { problem: 'too_long' }
  return { from: firstDay, to: toIsoDate(last + MS_PER_DAY) }
}

/** The last day that belongs to the period. */
export function lastDayOf(period: StatementPeriod): string {
  return toIsoDate(Date.parse(period.to) - MS_PER_DAY)
}

/** The most recent calendar month that has ended, in UTC. */
export function previousMonth(now: Date): StatementPeriod {
  const [year, month] = [now.getUTCFullYear(), now.getUTCMonth()]
  return { from: toIsoDate(Date.UTC(year, month - 1)), to: toIsoDate(Date.UTC(year, month)) }
}

function toTime(day: string): number | null {
  const time = /^\d{4}-\d{2}-\d{2}$/.test(day) ? Date.parse(day) : Number.NaN
  return Number.isNaN(time) ? null : time
}

function toIsoDate(time: number): string {
  return new Date(time).toISOString().slice(0, 10)
}
