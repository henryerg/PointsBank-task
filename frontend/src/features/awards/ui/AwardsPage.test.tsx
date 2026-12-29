import { screen, within } from '@testing-library/react'
import { beforeEach, describe, expect, test } from 'vitest'
import { fakeApi, json, refusal, timeout } from '../../../test/fakeApi.ts'
import { renderApp } from '../../../test/renderApp.tsx'

const AWARDS = 'POST /buyers/b1/awards'
const HISTORY = 'GET /buyers/b1/awards'
const REVERSALS = 'POST /buyers/b1/awards/a1/reversals'

const newAward = {
  id: 'a9',
  membership_number: 'MEMBER0001',
  points: 200,
  cost_cents: 170,
  eur_per_point: '0.0085',
  awarded_at: '2026-01-10T09:00:00.000000Z',
}

const reversalOf = (points: number, refund_cents: number) => ({
  id: `r${points}`,
  points,
  refund_cents,
  reversed_at: '2026-01-11T09:00:00.000000Z',
})

const listed = (reversals: ReturnType<typeof reversalOf>[] = []) =>
  json({ data: [{ ...newAward, id: 'a1', reversals }], next_cursor: null })

let api: ReturnType<typeof fakeApi>

beforeEach(() => {
  api = fakeApi()
  api.on('GET /buyers', () => json({ data: [{ id: 'b1', name: 'Alpine Hotels' }] }))
  api.on('GET /buyers/b1/balance', () => json({ data: { balance_cents: 123_456 } }))
  api.on(HISTORY, () => json({ data: [], next_cursor: null }))
})

async function openAwards() {
  const user = renderApp()
  await user.selectOptions(await screen.findByLabelText('Buyer'), 'Alpine Hotels')
  return user
}

async function fillAndSubmit(user: Awaited<ReturnType<typeof openAwards>>, points = '200') {
  await user.type(screen.getByLabelText('Membership number'), 'member0001')
  await user.type(screen.getByLabelText('Points'), points)
  await user.click(screen.getByRole('button', { name: 'Award points' }))
}

describe('awarding points', () => {
  test('shows the balance, then what was charged and at which price', async () => {
    api.on(AWARDS, () => json({ data: newAward }, 201))
    const user = await openAwards()
    expect(await screen.findByText('€1,234.56')).toBeInTheDocument()

    await fillAndSubmit(user)

    expect(await screen.findByText('200 points awarded to member MEMBER0001.')).toBeInTheDocument()
    expect(screen.getByText('€1.70')).toBeInTheDocument()
    expect(screen.getByText('€0.0085 per point')).toBeInTheDocument()
    expect(api.requestsTo(AWARDS)).toMatchObject([
      { body: { membership_number: 'MEMBER0001', points: 200 } },
    ])
    // The balance and the history are read again.
    expect(api.requestsTo('GET /buyers/b1/balance')).toHaveLength(2)
    expect(api.requestsTo(HISTORY)).toHaveLength(2)
  })

  test('explains invalid input and sends nothing', async () => {
    const user = await openAwards()
    await user.type(screen.getByLabelText('Points'), '1.5')
    await user.click(screen.getByRole('button', { name: 'Award points' }))

    expect(screen.getByLabelText('Membership number')).toBeInvalid()
    expect(screen.getByLabelText('Points')).toHaveAccessibleDescription(
      'Enter a whole number of points, at least 1.',
    )
    expect(api.requestsTo(AWARDS)).toHaveLength(0)
  })

  test('says how much is missing when the balance is insufficient', async () => {
    api.on(AWARDS, () =>
      refusal(422, 'insufficient_balance', 'No.', { required_cents: 170, available_cents: 100 }),
    )
    const user = await openAwards()
    await fillAndSubmit(user)

    expect(await screen.findByRole('alert')).toHaveTextContent(
      'Insufficient prepaid balance: the award costs €1.70, but only €1.00 is available.',
    )
    expect(api.requestsTo(AWARDS)).toHaveLength(1)
  })

  test('shows other refusals in the words of the API', async () => {
    api.on(AWARDS, () => refusal(404, 'member_not_found', 'No member has this number.'))
    const user = await openAwards()
    await fillAndSubmit(user)

    expect(await screen.findByRole('alert')).toHaveTextContent('No member has this number.')
  })

  test('sends one request, however often the button is pressed', async () => {
    let answer = (_response: Response) => {}
    api.on(AWARDS, () => new Promise<Response>((resolve) => (answer = resolve)))
    const user = await openAwards()
    await fillAndSubmit(user)

    const button = screen.getByRole('button', { name: 'Awarding…' })
    expect(button).toBeDisabled()
    await user.dblClick(button)
    await user.type(screen.getByLabelText('Points'), '{Enter}')
    answer(json({ data: newAward }, 201))

    await screen.findByText(/awarded to member/)
    expect(api.requestsTo(AWARDS)).toHaveLength(1)
  })
})

describe('idempotency keys', () => {
  const sentKeys = () => api.requestsTo(AWARDS).map((request) => request.idempotencyKey)

  test('automatic and manual retries of an unanswered award keep its key', async () => {
    api.on(AWARDS, timeout, timeout, () => json({ data: newAward }, 201))
    const user = await openAwards()
    await fillAndSubmit(user)

    expect(await screen.findByRole('alert')).toHaveTextContent('could not confirm')
    expect(sentKeys()).toHaveLength(2)

    await user.click(screen.getByRole('button', { name: 'Retry the same award' }))
    await screen.findByText(/awarded to member/)

    expect(sentKeys()).toHaveLength(3)
    expect(new Set(sentKeys()).size).toBe(1)
  })

  test('the key of an unanswered award survives a visit to another page', async () => {
    api.on(AWARDS, timeout, timeout, () => json({ data: newAward }, 201))
    const user = await openAwards()
    await fillAndSubmit(user)
    await screen.findByRole('alert')

    await user.click(screen.getByRole('link', { name: 'Statements' }))
    await user.click(await screen.findByRole('link', { name: 'Awards' }))
    await screen.findByRole('heading', { name: 'Recent awards' })
    await fillAndSubmit(user)
    await screen.findByText(/awarded to member/)

    expect(new Set(sentKeys()).size).toBe(1)
  })

  test('changed content gets a new key', async () => {
    api.on(AWARDS, timeout, timeout, () => json({ data: newAward }, 201))
    const user = await openAwards()
    await fillAndSubmit(user)
    await screen.findByRole('alert')

    await user.type(screen.getByLabelText('Points'), '0')
    expect(screen.queryByRole('alert')).not.toBeInTheDocument()
    await user.click(screen.getByRole('button', { name: 'Award points' }))
    await screen.findByText(/awarded to member/)

    expect(sentKeys()[1]).toBe(sentKeys()[0])
    expect(sentKeys()[2]).not.toBe(sentKeys()[0])
  })

  test('an identical award after a successful one is a new operation', async () => {
    api.on(AWARDS, () => json({ data: newAward }, 201))
    const user = await openAwards()
    await fillAndSubmit(user)
    await user.click(await screen.findByRole('button', { name: 'Make another award' }))
    await fillAndSubmit(user)
    await screen.findByText(/awarded to member/)

    expect(new Set(sentKeys()).size).toBe(2)
  })

  test('a conflict is explained, is not retried and gives up the key', async () => {
    api.on(
      AWARDS,
      () => refusal(409, 'idempotency_conflict', 'Already used.'),
      () => json({ data: newAward }, 201),
    )
    const user = await openAwards()
    await fillAndSubmit(user)

    expect(await screen.findByRole('alert')).toHaveTextContent(
      'conflicts with an earlier request and was not recorded',
    )
    expect(sentKeys()).toHaveLength(1)

    await user.click(screen.getByRole('button', { name: 'Award points' }))
    await screen.findByText(/awarded to member/)
    expect(new Set(sentKeys()).size).toBe(2)
  })
})

describe('reversing an award', () => {
  const reverseButton = { name: 'Reverse award of 200 points to MEMBER0001' }

  test('reverses everything that remains after a confirmation', async () => {
    api.on(HISTORY, () => listed([reversalOf(50, 42)]), () => listed([reversalOf(50, 42), reversalOf(150, 128)]))
    api.on(REVERSALS, () => json({ data: reversalOf(150, 128) }, 201))
    const user = await openAwards()

    const award = within(await screen.findByRole('listitem'))
    expect(award.getByText('50 points')).toBeInTheDocument()
    expect(award.getByText('150 points')).toBeInTheDocument()
    expect(award.getByText('€0.0085 per point')).toBeInTheDocument()

    await user.click(award.getByRole('button', reverseButton))
    await user.click(screen.getByRole('button', { name: 'Review reversal' }))
    expect(api.requestsTo(REVERSALS)).toHaveLength(0)
    await user.click(screen.getByRole('button', { name: 'Confirm reversal' }))

    expect(await screen.findByText(/€1.28 refunded/)).toBeInTheDocument()
    expect(api.requestsTo(REVERSALS)).toMatchObject([{ body: { points: 150 } }])

    expect(await screen.findByText(/Fully reversed/)).toBeInTheDocument()
    await user.click(screen.getByRole('button', { name: 'Close' }))
    expect(screen.queryByRole('button', reverseButton)).not.toBeInTheDocument()
  })

  test('reverses some points, but not more than remain', async () => {
    api.on(HISTORY, () => listed([reversalOf(50, 42)]))
    api.on(REVERSALS, () => json({ data: reversalOf(20, 17) }, 201))
    const user = await openAwards()
    await user.click(await screen.findByRole('button', reverseButton))
    await user.click(screen.getByLabelText('Some of them'))

    const points = screen.getByLabelText('Points to reverse')
    await user.type(points, '151')
    await user.click(screen.getByRole('button', { name: 'Review reversal' }))
    expect(points).toHaveAccessibleDescription('Enter a whole number of points, from 1 to 150.')

    await user.clear(points)
    await user.type(points, '20')
    await user.click(screen.getByRole('button', { name: 'Review reversal' }))
    await user.click(screen.getByRole('button', { name: 'Confirm reversal' }))

    expect(await screen.findByText(/20 points reversed. €0.17 refunded/)).toBeInTheDocument()
    expect(api.requestsTo(REVERSALS)).toMatchObject([{ body: { points: 20 } }])
  })

  test('retries an unanswered reversal with the points and key that were confirmed', async () => {
    // The first attempt was recorded, which the refreshed history shows.
    api.on(HISTORY, () => listed(), () => listed([reversalOf(200, 170)]))
    api.on(REVERSALS, timeout, timeout, () => json({ data: reversalOf(200, 170) }, 201))
    const user = await openAwards()
    await user.click(await screen.findByRole('button', reverseButton))
    await user.click(screen.getByRole('button', { name: 'Review reversal' }))
    await user.click(screen.getByRole('button', { name: 'Confirm reversal' }))
    await screen.findByText(/Fully reversed/)
    await user.click(screen.getByRole('button', { name: 'Retry the same reversal' }))

    expect(await screen.findByText(/€1.70 refunded/)).toBeInTheDocument()
    const sent = api.requestsTo(REVERSALS)
    expect(sent.map((request) => request.body)).toEqual(Array(3).fill({ points: 200 }))
    expect(new Set(sent.map((request) => request.idempotencyKey)).size).toBe(1)
  })

  test('explains that someone else reversed the award in the meantime', async () => {
    api.on(HISTORY, () => listed())
    api.on(REVERSALS, () =>
      refusal(422, 'reversal_exceeds_remaining', 'No.', { remaining_points: 3 }),
    )
    const user = await openAwards()
    await user.click(await screen.findByRole('button', reverseButton))
    await user.click(screen.getByRole('button', { name: 'Review reversal' }))
    await user.click(screen.getByRole('button', { name: 'Confirm reversal' }))

    expect(await screen.findByRole('alert')).toHaveTextContent('only 3 points left to reverse')
  })
})

describe('the history', () => {
  test('is loading, then empty', async () => {
    let answer = (_response: Response) => {}
    api.on(HISTORY, () => new Promise<Response>((resolve) => (answer = resolve)))
    await openAwards()

    expect(screen.getByText('Loading awards…')).toBeInTheDocument()
    answer(json({ data: [], next_cursor: null }))
    expect(
      await screen.findByText('This buyer has not awarded any points yet.'),
    ).toBeInTheDocument()
  })

  test('can be requested again after a failure', async () => {
    api.on(HISTORY, timeout, timeout, () => listed())
    const user = await openAwards()

    await user.click(await screen.findByRole('button', { name: 'Try again' }))
    expect(await screen.findByText('Member MEMBER0001')).toBeInTheDocument()
  })

  test('loads older awards on request', async () => {
    api.on(
      HISTORY,
      () => json({ data: [{ ...newAward, reversals: [] }], next_cursor: 'a9' }),
      () => listed(),
    )
    const user = await openAwards()
    await user.click(await screen.findByRole('button', { name: 'Show older awards' }))

    expect(await screen.findAllByText('Member MEMBER0001')).toHaveLength(2)
    expect(api.requestsTo(HISTORY)[1]?.query.cursor).toBe('a9')
    expect(screen.queryByRole('button', { name: 'Show older awards' })).not.toBeInTheDocument()
  })
})
