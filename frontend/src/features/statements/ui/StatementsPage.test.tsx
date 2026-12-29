import { fireEvent, screen, within } from '@testing-library/react'
import { beforeEach, expect, test } from 'vitest'
import { fakeApi, json, refusal, timeout } from '../../../test/fakeApi.ts'
import { renderApp } from '../../../test/renderApp.tsx'

const READ = 'GET /buyers/b1/statements'
const FINALIZE = 'POST /buyers/b1/statements'

const topUp = {
  id: 'e1',
  type: 'top_up',
  occurred_at: '2026-01-02T09:00:00.000000Z',
  amount_cents: 100_000,
  award_id: null,
  membership_number: null,
  points: null,
  eur_per_point: null,
}

const awardAt = (id: string, eur_per_point: string, amount_cents: number) => ({
  ...topUp,
  id,
  type: 'award',
  amount_cents,
  award_id: id,
  membership_number: 'MEMBER0001',
  points: 101,
  eur_per_point,
})

// The totals deliberately do not follow from the entries: they must be shown as received.
const statement = (overrides = {}) =>
  json({
    data: {
      id: null,
      buyer_id: 'b1',
      status: 'closed',
      period: { from: '2026-01-01', to: '2026-02-01' },
      as_of: '2026-02-01T08:00:00.000000Z',
      currency: 'EUR',
      totals: {
        opening_balance_cents: 1_111,
        top_ups_cents: 2_222,
        awards_cents: 3_333,
        reversals_cents: 4_444,
        closing_balance_cents: 5_555,
      },
      entries: [
        topUp,
        awardAt('e2', '0.0085', 86),
        awardAt('e3', '0.012345', 125),
        { ...awardAt('e4', '0.0085', 42), type: 'reversal', points: 50 },
      ],
      ...overrides,
    },
  })

let api: ReturnType<typeof fakeApi>

beforeEach(() => {
  api = fakeApi()
  api.on('GET /buyers', () => json({ data: [{ id: 'b1', name: 'Alpine Hotels' }] }))
})

async function showStatement(firstDay = '2026-01-01', lastDay = '2026-01-31') {
  const user = renderApp('statements')
  await user.selectOptions(await screen.findByLabelText('Buyer'), 'Alpine Hotels')
  fireEvent.change(screen.getByLabelText('First day'), { target: { value: firstDay } })
  fireEvent.change(screen.getByLabelText('Last day'), { target: { value: lastDay } })
  await user.click(screen.getByRole('button', { name: 'Show statement' }))
  return user
}

test('shows the figures of the backend unchanged', async () => {
  api.on(READ, () => statement())
  await showStatement()

  const figures = [
    ['Opening balance', '€11.11'],
    ['Top-ups', '+€22.22'],
    ['Awards', '−€33.33'],
    ['Reversals', '+€44.44'],
    ['Closing balance', '€55.55'],
  ] as const
  await screen.findByText('Opening balance')
  for (const [label, amount] of figures) {
    expect(screen.getByText(label, { selector: 'dt' }).nextSibling).toHaveTextContent(amount)
  }
  expect(api.requestsTo(READ)[0]?.query).toEqual({ from: '2026-01-01', to: '2026-02-01' })
})

test('shows every entry with the price of its own award', async () => {
  api.on(READ, () => statement())
  await showStatement()

  const rows = within(await screen.findByRole('table')).getAllByRole('row').slice(1)
  const cells = rows.map((row) =>
    within(row)
      .getAllByRole('cell')
      .map((cell) => cell.textContent),
  )
  const time = '2026-01-02 09:00:00 UTC'
  expect(cells).toEqual([
    [time, 'Top-up', '', '', '', '+€1,000.00'],
    [time, 'Award', 'MEMBER0001', '101 points', '€0.0085 per point', '−€0.86'],
    [time, 'Award', 'MEMBER0001', '101 points', '€0.012345 per point', '−€1.25'],
    [time, 'Reversal', 'MEMBER0001', '50 points', '€0.0085 per point', '+€0.42'],
  ])
})

test('says when a period has no entries', async () => {
  api.on(READ, () => statement({ entries: [] }))
  await showStatement()

  expect(await screen.findByText('There are no entries in this period.')).toBeInTheDocument()
})

test('explains an invalid period and sends nothing', async () => {
  await showStatement('2026-02-01', '2026-01-31')

  expect(screen.getByLabelText('Last day')).toHaveAccessibleDescription(
    'The last day must not be before the first day.',
  )
  expect(api.requestsTo(READ)).toHaveLength(0)
})

test('shows that it is loading, and offers to try again after a failure', async () => {
  let fail = (_error: Response) => {}
  api.on(
    READ,
    () => new Promise<Response>((resolve) => (fail = resolve)),
    () => statement(),
  )
  const user = await showStatement()
  expect(screen.getByText('Loading statement…')).toBeInTheDocument()

  fail(refusal(404, 'buyer_not_found', 'No buyer has this ID.'))
  expect(await screen.findByRole('alert')).toHaveTextContent('No buyer has this ID.')

  await user.click(screen.getByRole('button', { name: 'Try again' }))
  expect(await screen.findByRole('table')).toBeInTheDocument()
})

test('finalizes a closed statement after a confirmation', async () => {
  api.on(READ, () => statement())
  api.on(FINALIZE, () => statement({ id: 's1', status: 'finalized' }))
  const user = await showStatement()

  await user.click(await screen.findByRole('button', { name: 'Finalize statement' }))
  expect(api.requestsTo(FINALIZE)).toHaveLength(0)
  await user.click(screen.getByRole('button', { name: 'Confirm finalization' }))

  expect(await screen.findByText(/Finalized: this statement is stored/)).toBeInTheDocument()
  expect(screen.queryByRole('button', { name: 'Finalize statement' })).not.toBeInTheDocument()
  expect(api.requestsTo(FINALIZE)).toMatchObject([
    { body: { from: '2026-01-01', to: '2026-02-01' } },
  ])
})

test('says when it is not known whether a statement was finalized', async () => {
  api.on(READ, () => statement())
  api.on(FINALIZE, timeout, timeout, () => statement({ id: 's1', status: 'finalized' }))
  const user = await showStatement()
  await user.click(await screen.findByRole('button', { name: 'Finalize statement' }))
  await user.click(screen.getByRole('button', { name: 'Confirm finalization' }))

  expect(await screen.findByRole('alert')).toHaveTextContent('could not confirm')
  await user.click(screen.getByRole('button', { name: 'Try again' }))
  expect(await screen.findByText(/Finalized: this statement is stored/)).toBeInTheDocument()
})

test.each(['open', 'finalized'])('an %s statement cannot be finalized', async (status) => {
  api.on(READ, () => statement({ status }))
  await showStatement()

  await screen.findByRole('table')
  expect(screen.queryByRole('button', { name: 'Finalize statement' })).not.toBeInTheDocument()
})
