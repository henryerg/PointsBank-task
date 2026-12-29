import { type FormEvent, useState } from 'react'
import { Button } from '../../../shared/ui/Button.tsx'
import { TextField } from '../../../shared/ui/TextField.tsx'
import {
  lastDayOf,
  type PeriodProblem,
  periodOfDays,
  type StatementPeriod,
} from '../domain/StatementPeriod.ts'

const explanations: Record<PeriodProblem, string> = {
  incomplete: 'Enter both dates.',
  reversed: 'The last day must not be before the first day.',
  too_long: 'A period can have at most 366 days.',
}

interface PeriodFormProps {
  initialPeriod: StatementPeriod
  onSubmit: (period: StatementPeriod) => void
}

export function PeriodForm({ initialPeriod, onSubmit }: PeriodFormProps) {
  const [firstDay, setFirstDay] = useState(initialPeriod.from)
  const [lastDay, setLastDay] = useState(lastDayOf(initialPeriod))
  const [problem, setProblem] = useState<PeriodProblem | null>(null)

  function submit(event: FormEvent) {
    event.preventDefault()
    const period = periodOfDays(firstDay, lastDay)
    if ('problem' in period) {
      setProblem(period.problem)
    } else {
      setProblem(null)
      onSubmit(period)
    }
  }

  return (
    <form noValidate onSubmit={submit} className="space-y-4">
      <div className="grid gap-4 sm:grid-cols-2">
        <TextField
          type="date"
          label="First day"
          value={firstDay}
          onChange={setFirstDay}
          hint="Days begin and end at midnight UTC"
        />
        <TextField
          type="date"
          label="Last day"
          value={lastDay}
          onChange={setLastDay}
          hint="Included in the statement"
          error={problem && explanations[problem]}
        />
      </div>
      <Button type="submit">Show statement</Button>
    </form>
  )
}
